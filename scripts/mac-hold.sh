#!/usr/bin/env bash
# Runs ON THE MAC, in the clone, called over SSH by scripts/mac-run.sh: the Mac half of a round
# as a run that holds the Mac alone, lives without the connection that started it, and can be
# asked about and ended by its id.
#   scripts/mac-hold.sh start <id>    refuses while another run holds the Mac or the disk is
#                                     nearly full; else starts scripts/mac-tests.sh <id> detached,
#                                     in a session of its own, and returns at once
#   scripts/mac-hold.sh status <id>   "done <status>", "running <the last step>" or "gone"
#   scripts/mac-hold.sh stop <id>     ends that run's own processes, deletes its simulators
#   scripts/mac-hold.sh run <id>      what `start` starts; not called by hand
# The lock is test-runs/.running: the run's id, the process that leads it, when it began. A lock
# whose process is gone is removed by whoever finds it. The environment `start` is called with
# is the run's (MUXWAY_ONLY, MUXWAY_TESTS, MUXWAY_CONFIGS, …; see scripts/mac-tests.sh).
#   MUXWAY_MAC_FREE_GIB    the free space under which no run starts (default 10); nothing is deleted
#   MUXWAY_MAC_PRIORITY    `normal` runs the tests at the machine's usual priority; otherwise
#                          they run in the background class, behind the owner's own work
# It installs nothing and changes no setting. Only this run's processes and simulators are
# ever ended or deleted: the processes by the session `start` made for them, the simulators by
# the run's id in their names.
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
cmd=${1:?start, status, stop or run}; id=${2:?run id}
case "$id" in *[!A-Za-z0-9-]*|"") echo "not a run id" >&2; exit 2 ;; esac
lock=test-runs/.running
out="test-runs/$id"

field() { sed -n "s/^$1=//p" "$lock" 2>/dev/null | head -1 | tr -cd 'A-Za-z0-9:-'; }
# The run that holds the Mac, as "<id> <since>", or nothing: a lock left by a process that is
# gone is removed here.
holder() {
    [ -f "$lock" ] || return 1
    local pid; pid=$(field pid | tr -cd '0-9')
    if [ -n "$pid" ] && [ "$pid" -gt 1 ] && kill -0 "$pid" 2>/dev/null; then
        echo "$(field id) $(field since)"
        return 0
    fi
    rm -f "$lock"
    return 1
}

case "$cmd" in
start)
    if held=$(holder); then echo "busy $held"; exit 3; fi
    # A run's process without a lock: one started before there was a lock, or by hand.
    if pgrep -f 'scripts/mac-tests[.]sh' >/dev/null 2>&1; then echo "busy another-run unknown"; exit 3; fi
    floor=${MUXWAY_MAC_FREE_GIB:-10}
    case "$floor" in *[!0-9]*|"") floor=10 ;; esac
    free=$(df -Pk . | awk 'NR==2 {print int($4 / 1048576)}')
    if [ "${free:-0}" -lt "$floor" ]; then echo "nospace $free $floor"; exit 4; fi
    mkdir -p "$out"
    # A session of its own: the run outlives this connection, and its processes can be ended
    # as one group, apart from anything else on the machine.
    nohup python3 -c 'import os, sys; os.setsid(); os.execvp(sys.argv[1], sys.argv[1:])' \
        bash scripts/mac-hold.sh run "$id" </dev/null >"$out/held.log" 2>&1 &
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        [ "$(field id)" = "$id" ] && { echo started; exit 0; }
        sleep 1
    done
    echo "notstarted"; exit 5
    ;;
run)
    mkdir -p "$out"
    printf 'id=%s\npid=%s\nsince=%s\n' "$id" "$$" "$(date -u +%Y-%m-%dT%H:%MZ)" > "$lock"
    trap '[ "$(field id)" = "$id" ] && rm -f "$lock"' EXIT
    trap 'exit 143' INT TERM HUP
    quiet=()
    if [ "${MUXWAY_MAC_PRIORITY:-}" != normal ]; then
        if command -v taskpolicy >/dev/null 2>&1; then quiet=(taskpolicy -b); else quiet=(nice -n 10); fi
    fi
    code=0
    ${quiet[@]+"${quiet[@]}"} bash scripts/mac-tests.sh "$id" || code=$?
    # The script writes its status last; one that ended before that still leaves one.
    [ -f "$out/status" ] || echo "$code" > "$out/status"
    exit "$code"
    ;;
status)
    if [ -f "$out/status" ]; then
        echo "done $(tr -cd '0-9' < "$out/status" | head -c 3)"
    elif held=$(holder) && [ "${held%% *}" = "$id" ]; then
        echo "running $(tail -1 "$out/timings.txt" 2>/dev/null | tr -cd 'A-Za-z0-9 :,.-' | cut -c1-80)"
    else
        echo gone
    fi
    ;;
stop)
    if [ "$(field id)" = "$id" ]; then
        pid=$(field pid | tr -cd '0-9')
        if [ -n "$pid" ] && [ "$pid" -gt 1 ] && kill -0 "$pid" 2>/dev/null; then
            # The run's own session, and nothing that is not in it.
            kill -TERM -- "-$pid" 2>/dev/null
            for _ in 1 2 3 4 5; do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
            kill -KILL -- "-$pid" 2>/dev/null
        fi
        rm -f "$lock"
    fi
    # Its simulators, by its id in their names; no other simulator is looked at twice.
    xcrun simctl list devices 2>/dev/null \
        | sed -n "s/^ *muxway-$id-[A-Za-z0-9-]* (\([0-9A-Fa-f-]\{36\}\)).*/\1/p" \
        | while read -r device; do
            xcrun simctl shutdown "$device" >/dev/null 2>&1
            xcrun simctl delete "$device" >/dev/null 2>&1
        done
    [ -f "$out/status" ] || echo 1 > "$out/status"
    echo stopped
    ;;
*)
    echo "not a command: $cmd (start, status, stop)" >&2; exit 2 ;;
esac
