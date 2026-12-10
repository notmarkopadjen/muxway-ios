#!/usr/bin/env bash
# A throwaway hub, agent and tmux server on loopback, for the UI tests on the Mac's simulators
# (reached through a loopback port the run's own SSH session forwards). Never a real machine:
# everything lives under one temporary directory and one private tmux socket, and ends with
# `stop`.
#   scripts/test-hub.sh start <run directory> <core binary>   writes <run>/hub.env: MUXWAY_HUB, MUXWAY_TOKEN, HUB_PORT
#   scripts/test-hub.sh stop <run directory>
set -euo pipefail
cmd=${1:?start or stop}; run=${2:?run directory}
state="$run/hub-state"
case "$cmd" in
start)
    bin=${3:?core binary}
    mkdir -p "$run/logs/ui" "$state"
    dir=$(mktemp -d "${TMPDIR:-/tmp}/mxw-ios-XXXXXX")
    chmod 700 "$dir"
    port=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
    sock="mxw-ios-$port"
    url="http://127.0.0.1:$port"
    printf '%s\n' "$dir" > "$state/dir"; printf '%s\n' "$sock" > "$state/sock"
    # `box`, for the pane's own shell: a frame of box drawing as wide as the pane is at that
    # moment, then a question with fixed answers put to the pane's owner, and the answer.
    mkdir -p "$dir/bin"
    cat > "$dir/bin/box" <<BOX
#!/bin/bash
w=\$(tput cols)
line() { printf '%s' "\$1"; printf '─%.0s' \$(seq \$((w - 2))); printf '%s\\n' "\$2"; }
line ┌ ┐
for word in synthetic "\$w columns" "box ends here"; do printf '│ %-*s│\\n' \$((w - 3)) "\$word"; done
line └ ┘
echo "before asking"
echo "answer: \$("$bin" ask --dir "$dir/agent" --pane "\$TMUX_PANE" --text "Deploy the build?" --choice yes --choice no --timeout 5m)"
BOX
    chmod 700 "$dir/bin/box"
    # A frame drawn once at 110 columns, for a pane this client may only read (it cannot size it).
    { printf '┌'; printf '─%.0s' $(seq 108); printf '┐\n'
      for word in "drawn at 110 columns" "read only" "box ends here"; do printf '│ %-107s│\n' "$word"; done
      printf '└'; printf '─%.0s' $(seq 108); printf '┘\n'; } > "$dir/wide.txt"
    shell="env -i PATH=/usr/bin:/bin:$dir/bin TERM=xterm LANG=C.UTF-8 PS1='$ ' TMUX_PANE=\$TMUX_PANE bash --norc --noprofile"
    tmux -L "$sock" -f /dev/null new-session -d -s work -n shell -x 80 -y 24 "$shell"
    tmux -L "$sock" set-option -g default-command "$shell"
    tmux -L "$sock" select-pane -t work:0.0 -T test-pane
    tmux -L "$sock" new-session -d -s wide -n frame -x 120 -y 30 "cat '$dir/wide.txt'; exec $shell"
    tmux -L "$sock" select-pane -t wide:0.0 -T wide-pane
    # A program that has the mouse: `cat -v` after turning mouse reporting on (SGR), so each wheel
    # notch the client turns shows on the screen as the bytes the program got (`^[[<64;x;yM` up,
    # 65 down). Its session sorts after the others, so the first two panes stay `work` and `wide`.
    # ^C starts it over: the screen and the history cleared, `wheel here` with the next number.
    # One hub serves every configuration of a round, one after another, and the notches of one
    # stayed on the screen for the next (a wheeldown the test had not turned, `wheel here`
    # scrolled away: issue #19), so a test asks for a screen of its own first.
    tmux -L "$sock" new-session -d -s x-wheel -n mouse -x 80 -y 24 "n=0; trap : INT; while :; do n=\$((n+1)); printf '\\033[H\\033[2J\\033[3Jwheel here %s\\n\\033[?1000h\\033[?1006h' \$n; cat -v; done"
    tmux -L "$sock" select-pane -t x-wheel:0.0 -T wheel-pane
    "$bin" hub serve --dir "$dir/hub" --listen "127.0.0.1:$port" --public-url "$url" >> "$run/logs/ui/hub.log" 2>&1 &
    echo $! > "$state/hub.pid"
    for _ in $(seq 100); do [ -S "$dir/hub/admin.sock" ] && break; sleep 0.1; done
    [ -S "$dir/hub/admin.sock" ] || { echo "the test hub did not start" >&2; exit 1; }
    code=$("$bin" hub pair-code --dir "$dir/hub" --host alice-laptop)
    "$bin" agent pair --dir "$dir/agent" "$code" >/dev/null
    "$bin" agent run --dir "$dir/agent" --tmux-name "$sock" --allow-sessions --allow-close >> "$run/logs/ui/agent.log" 2>&1 &
    echo $! > "$state/agent.pid"
    for _ in $(seq 100); do "$bin" hub agents --dir "$dir/hub" | grep -q "alice-laptop.*online" && break; sleep 0.1; done
    "$bin" expose --tmux-name "$sock" -t work:0.0 --write >/dev/null
    "$bin" expose --tmux-name "$sock" -t wide:0.0 >/dev/null
    "$bin" expose --tmux-name "$sock" -t x-wheel:0.0 --write >/dev/null
    token=$("$bin" hub token create --dir "$dir/hub" --name phone --read 'alice-laptop/*' --write 'alice-laptop/*')
    # The token is the run's secret: it is searched for in every log afterwards.
    umask 077
    printf 'MUXWAY_HUB=%s\nMUXWAY_TOKEN=%s\nHUB_PORT=%s\n' "$url" "$token" "$port" > "$run/hub.env"
    printf '%s\n' "$token" >> "$state/secrets"
    ;;
stop)
    [ -d "$state" ] || exit 0
    for p in agent hub; do
        [ -f "$state/$p.pid" ] && kill "$(cat "$state/$p.pid")" 2>/dev/null || true
    done
    [ -f "$state/sock" ] && tmux -L "$(cat "$state/sock")" kill-server 2>/dev/null || true
    if [ -f "$state/dir" ]; then
        dir=$(cat "$state/dir")
        for key in hub/hub.key agent/agent.key; do [ -f "$dir/$key" ] && cat "$dir/$key" >> "$state/secrets" || true; done
        case "$dir" in */mxw-ios-*) rm -rf "${dir:?}" ;; esac
    fi
    rm -f "$run/hub.env"
    ;;
*) echo "start or stop" >&2; exit 1 ;;
esac
