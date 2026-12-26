#!/usr/bin/env bash
# The Mac half of a run, started from this machine over SSH: the commit under test goes to the
# clone on the Mac as a git bundle (never through GitHub), a throwaway hub is started here and
# its loopback port forwarded while the run lasts, scripts/mac-tests.sh runs there, and its
# scrubbed output is copied back into <run directory>/mac.
#   scripts/mac-run.sh <run directory> <core binary>
#
# One run holds the Mac at a time, and a run does not hang on one connection:
#   - Before anything is copied, the Mac is asked whether a run is going there. One is: this
#     run is not started, <run directory>/mac-not-run.txt says who holds the Mac, exit 75. No
#     answer is not "no": exit 75 as well.
#   - The Mac half is started detached there (scripts/mac-hold.sh) and asked for its status over
#     short connections of their own, every MUXWAY_MAC_POLL seconds (default 30). A connection
#     that fails is made again; it is not the run's failure.
#   - The forward to the hub is a connection of its own, made again whenever it drops.
#   - A run still going after MUXWAY_MAC_DEADLINE seconds (default 5400, light 1200) is ended
#     there: its own processes and its own simulators. So is a run whose script here is
#     interrupted.
# MUXWAY_MAC is the SSH destination; it is the owner's own and is read from the environment
# only. MUXWAY_MAC_XCODE_BETA is the path, on the Mac, of an Xcode with the hinge API, for the
# open and part-folded configurations (see scripts/mac-tests.sh). MUXWAY_ONLY, MUXWAY_TESTS,
# MUXWAY_CONFIGS and MUXWAY_COMPARE are handed to that script as they are. MUXWAY_MAC_DIR is the
# clone there (default: sources/muxway-ios under the account's home).
# MUXWAY_MAC_LIGHT=1 is the run for a Mac somebody is working on: the build, the app's unit
# tests and the UI tests MUXWAY_TESTS names, on one simulator, no pose. MUXWAY_MAC_PRIORITY=normal
# runs at the machine's usual priority; otherwise the Mac half runs behind the owner's own work.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
run=${1:?run directory}; bin=${2:?core binary}
mac=${MUXWAY_MAC:?the SSH destination of the Mac}
clone=${MUXWAY_MAC_DIR:-sources/muxway-ios}
id=$(basename "$run")
case "$id" in *[!A-Za-z0-9-]*|"") echo "not a run id: $id" >&2; exit 1 ;; esac
case "$clone" in *[!A-Za-z0-9._/-]*|"") echo "not a clone path: MUXWAY_MAC_DIR" >&2; exit 1 ;; esac
commit=$(git rev-parse HEAD)
light=${MUXWAY_MAC_LIGHT:-}
poll=${MUXWAY_MAC_POLL:-30}
deadline=${MUXWAY_MAC_DEADLINE:-$([ "$light" = 1 ] && echo 1200 || echo 5400)}
for n in "$poll" "$deadline"; do
    case "$n" in *[!0-9]*|"") echo "not a number of seconds: $n" >&2; exit 1 ;; esac
done
# What is handed to the Mac's script goes on a command line there: plain words only.
for name in MUXWAY_ONLY MUXWAY_TESTS MUXWAY_CONFIGS MUXWAY_COMPARE MUXWAY_DUO_POSES MUXWAY_MAC_PRIORITY MUXWAY_MAC_FREE_GIB; do
    case "${!name:-}" in *[!A-Za-z0-9_,./-]*) echo "not a value for $name" >&2; exit 1 ;; esac
done
if [ "$light" = 1 ]; then
    MUXWAY_CONFIGS=${MUXWAY_CONFIGS:-iphone}
    MUXWAY_DUO_POSES=""
fi
ssh_opts=(-o BatchMode=yes -o ConnectTimeout=20 -o ServerAliveInterval=15 -o ServerAliveCountMax=4)
mkdir -p "$run/logs"
log="$run/logs/mac-run.log"
say() { printf '%s %s\n' "$(date -u +%H:%M:%S)" "$*" >> "$log"; }
# One short connection: a command there, with a deadline of its own.
on_mac() { timeout "${2:-60}" ssh "${ssh_opts[@]}" "$mac" "$1"; }
not_run() { echo "$1" > "$run/mac-not-run.txt"; say "not run: $1"; exit 75; }

# 1. Is a run going there? Asked before anything of this run reaches the Mac, and without the
# clone's own scripts: the clone is still at whatever commit the last run left it.
answer=$(timeout 40 ssh "${ssh_opts[@]}" "$mac" "bash -s -- '$clone'" 2>/dev/null <<'PROBE' | tail -1
cd "$1" 2>/dev/null || { echo noclone; exit 0; }
f=test-runs/.running
if [ -f "$f" ]; then
    pid=$(sed -n 's/^pid=//p' "$f" | head -1 | tr -cd '0-9')
    if [ -n "$pid" ] && [ "$pid" -gt 1 ] && kill -0 "$pid" 2>/dev/null; then
        echo "busy $(sed -n 's/^id=//p' "$f" | head -1 | tr -cd 'A-Za-z0-9-') since $(sed -n 's/^since=//p' "$f" | head -1 | tr -cd 'A-Za-z0-9:-')"
        exit 0
    fi
    rm -f "$f"
fi
if pgrep -f 'scripts/mac-tests[.]sh' >/dev/null 2>&1; then echo "busy a run without a lock"; exit 0; fi
echo free
PROBE
) || answer=""
case "$answer" in
free) ;;
busy*) not_run "a run holds the Mac: ${answer#busy }" ;;
noclone) not_run "the Mac has no clone at MUXWAY_MAC_DIR" ;;
*) not_run "the Mac did not say whether a run is going there" ;;
esac

# 2. What this run will do there, said before it does it.
if [ "$light" = 1 ]; then
    what="the light run: the build, the app's unit tests${MUXWAY_TESTS:+ and the named UI tests}, one simulator"
else
    what="configurations ${MUXWAY_CONFIGS:-package,watch,iphone,duo}${MUXWAY_DUO_POSES:+, iPhone Duo $MUXWAY_DUO_POSES (a second build, with the other Xcode)}"
fi
echo "The Mac half: $what; behind the Mac's own work unless MUXWAY_MAC_PRIORITY=normal; ended after $((deadline / 60)) minutes at the latest."
say "start: $what; deadline ${deadline}s"

bundle=$(mktemp "${TMPDIR:-/tmp}/muxway-ios-XXXXXX.bundle")
started=""; finished=""; keeper=""
stop_there() {
    local n
    for n in 1 2 3 4 5; do
        if [ "$(on_mac "cd '$clone' && scripts/mac-hold.sh stop '$id'" 60 2>/dev/null | tail -1)" = stopped ]; then
            say "the run was ended on the Mac: its processes and its simulators"
            return 0
        fi
        sleep "$poll"
    done
    say "the Mac could not be reached to end the run: it may still be going there"
    return 1
}
over() {
    if [ -n "$started" ] && [ -z "$finished" ]; then
        say "interrupted here: ending the run there"
        stop_there || true
    fi
    touch "$run/mac-over"
    if [ -n "$keeper" ]; then pkill -P "$keeper" 2>/dev/null || true; kill "$keeper" 2>/dev/null || true; fi
    rm -f "${bundle:?}"
    scripts/test-hub.sh stop "$run" >/dev/null 2>&1 || true
    rm -f "$run/mac-over"
}
trap over EXIT
trap 'exit 143' INT TERM HUP

git bundle create "$bundle" HEAD >/dev/null 2>&1
timeout 300 scp -q "${ssh_opts[@]}" "$bundle" "$mac:/tmp/muxway-ios-$id.bundle"
# The clone is moved to the commit under test; nothing else on the Mac is touched.
on_mac "set -e; cd '$clone'; git fetch -q '/tmp/muxway-ios-$id.bundle' HEAD; git checkout -q --detach '$commit'; rm -f '/tmp/muxway-ios-$id.bundle'; mkdir -p 'test-runs/$id'" 300

scripts/test-hub.sh start "$run" "$bin"
port=$(sed -n 's/^HUB_PORT=//p' "$run/hub.env")
timeout 120 scp -q "${ssh_opts[@]}" "$run/hub.env" "$mac:$clone/test-runs/$id/hub.env"

# The forward to the hub, a connection of its own for as long as the run lasts. -R binds the
# Mac's loopback only; the simulator shares it, so the app under test reaches the hub here at
# http://127.0.0.1:<port>, which a debug build alone accepts.
(
    while [ ! -f "$run/mac-over" ]; do
        ssh "${ssh_opts[@]}" -o ExitOnForwardFailure=yes -N -R "127.0.0.1:$port:127.0.0.1:$port" "$mac" >/dev/null 2>&1 || true
        [ -f "$run/mac-over" ] && break
        say "the forward to the hub dropped; made again"
        sleep 5
    done
) &
keeper=$!

# From here an interrupt ends the run there, whether or not its start was heard back.
started=1
said=$(on_mac "cd '$clone' && MUXWAY_ONLY='${MUXWAY_ONLY:-}' MUXWAY_TESTS='${MUXWAY_TESTS:-}' MUXWAY_CONFIGS='${MUXWAY_CONFIGS:-}' MUXWAY_COMPARE='${MUXWAY_COMPARE:-}' MUXWAY_DUO_POSES='${MUXWAY_DUO_POSES:-}' MUXWAY_LIGHT='$light' MUXWAY_MAC_PRIORITY='${MUXWAY_MAC_PRIORITY:-}' MUXWAY_MAC_FREE_GIB='${MUXWAY_MAC_FREE_GIB:-}' MUXWAY_XCODE_BETA=\"${MUXWAY_MAC_XCODE_BETA:-}\" scripts/mac-hold.sh start '$id'" 90 2>>"$log" | tail -1) || true
case "$said" in
started) ;;
busy*) started=""; not_run "a run holds the Mac: ${said#busy }" ;;
nospace*) started=""; set -- $said; not_run "the Mac's disk has ${2:-?} GiB free, under the ${3:-10} a run needs; nothing was deleted" ;;
*) not_run "the Mac half could not be started there" ;;
esac

# 3. Asked for its status until it has one, or until the deadline.
status=""; last=""; misses=0; began=$(date +%s)
while [ -z "$status" ]; do
    sleep "$poll"
    said=$(on_mac "cd '$clone' && scripts/mac-hold.sh status '$id'" 40 2>/dev/null | tail -1) || said=""
    case "$said" in
    "done "*) status=${said#done } ;;
    gone) say "the Mac half ended without a status"; status=1 ;;
    running*)
        [ "$misses" -gt 0 ] && say "the Mac answers again, after $misses that failed"
        misses=0
        [ "$said" = "$last" ] || say "there: ${said#running }"
        last=$said ;;
    *)
        misses=$((misses + 1))
        say "no answer from the Mac ($misses in a row); the run goes on there" ;;
    esac
    if [ -z "$status" ] && [ $(( $(date +%s) - began )) -ge "$deadline" ]; then
        say "the deadline of ${deadline}s passed"
        echo "ended at its deadline of $((deadline / 60)) minutes" > "$run/mac-deadline.txt"
        stop_there || true
        status=1
    fi
done
finished=1
case "$status" in *[!0-9]*|"") status=1 ;; esac

# 4. What it wrote, copied back; then only this run's own directory in the clone is removed,
# by its checked id.
mkdir -p "$run/mac"
copied=""
for _ in 1 2 3 4 5; do
    if timeout 600 scp -q -r "${ssh_opts[@]}" "$mac:$clone/test-runs/$id/." "$run/mac/"; then copied=1; break; fi
    say "the results could not be copied back; tried again"
    sleep "$poll"
done
if [ -n "$copied" ]; then
    on_mac "cd '$clone/test-runs' && rm -rf './$id'" 60 || true
else
    say "the results stay on the Mac, in the clone's test-runs/$id"
    status=1
fi
[ -d "$run/mac/xunit" ] && cp "$run/mac/xunit/"*.xml "$run/xunit/" 2>/dev/null || true
[ -f "$run/mac/environment-mac.txt" ] && cat "$run/mac/environment-mac.txt" >> "$run/environment.txt"
exit "$status"
