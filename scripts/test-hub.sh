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
    shell="env -i PATH=/usr/bin:/bin TERM=xterm LANG=C.UTF-8 PS1='$ ' bash --norc --noprofile"
    tmux -L "$sock" -f /dev/null new-session -d -s work -n shell -x 80 -y 24 "$shell"
    tmux -L "$sock" set-option -g default-command "$shell"
    tmux -L "$sock" select-pane -t work:0.0 -T test-pane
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
