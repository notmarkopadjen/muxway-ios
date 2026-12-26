#!/usr/bin/env bash
# The tests of scripts/mac-run.sh and scripts/mac-hold.sh, with no Mac: the "Mac" is a directory
# of this machine, `ssh` and `scp` are stand-ins that run there, scripts/mac-tests.sh is a
# stand-in that waits and writes a status, and `xcrun` one that lists and "deletes" simulators
# from a file. The two scripts under test are the real ones.
#   scripts/mac-run-selftest.sh [<xunit file>]
# Prints one line a case; exits 1 if any failed. Nothing outside its own temporary directory is
# touched, and no process it did not start is signalled.
set -uo pipefail
top=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
xunit=${1:-}
T=$(mktemp -d "${TMPDIR:-/tmp}/mxw-macrun-XXXXXX")
bystanders=""
cleanup() {
    for p in $bystanders; do kill "$p" 2>/dev/null; done
    # Whatever a failed case left running, by this directory in its command line or lock.
    if [ -f "$T/home/sources/muxway-ios/test-runs/.running" ]; then
        p=$(sed -n 's/^pid=//p' "$T/home/sources/muxway-ios/test-runs/.running" | tr -cd '0-9')
        [ -n "$p" ] && [ "$p" -gt 1 ] && kill -KILL -- "-$p" 2>/dev/null
    fi
    rm -rf "${T:?}"
}
trap cleanup EXIT

# The stand-ins.
mkdir -p "$T/bin" "$T/home/sources" "$T/here/scripts"
cat > "$T/bin/ssh" <<'SH'
#!/usr/bin/env bash
# ssh, run here: options are dropped, the command runs in the "Mac"'s home. $T/down: no answer.
# $T/drop holds a number: that many status questions fail first.
forward=""
while [ $# -gt 0 ]; do
    case "$1" in
    -o|-R) shift 2 ;;
    -N) forward=1; shift ;;
    -q) shift ;;
    *) break ;;
    esac
done
shift # the destination
[ -f "$MXW_T/down" ] && exit 255
if [ -n "$forward" ]; then exec sleep 100000; fi
case "$*" in *"mac-hold.sh status"*)
    n=$(cat "$MXW_T/drop" 2>/dev/null || echo 0)
    if [ "$n" -gt 0 ]; then echo $((n - 1)) > "$MXW_T/drop"; exit 255; fi ;;
esac
cd "$MXW_T/home" && HOME="$MXW_T/home" PATH="$MXW_T/macbin:$PATH" exec bash -c "$*"
SH
cat > "$T/bin/scp" <<'SH'
#!/usr/bin/env bash
while [ $# -gt 0 ]; do
    case "$1" in -o) shift 2 ;; -q|-r) shift ;; *) break ;; esac
done
[ -f "$MXW_T/down" ] && exit 255
there() { case "$1" in *:/*) echo "${1#*:}" ;; *:*) echo "$MXW_T/home/${1#*:}" ;; *) echo "$1" ;; esac; }
src=$(there "$1"); dst=$(there "$2")
case "$src" in */.) cp -r "$src" "$dst" ;; *) cp -r "$src" "$dst" ;; esac
SH
mkdir -p "$T/macbin"
cat > "$T/macbin/xcrun" <<'SH'
#!/usr/bin/env bash
[ "$1" = simctl ] || exit 0
case "$2" in
list) cat "$HOME/sims.txt" 2>/dev/null ;;
delete) echo "$3" >> "$HOME/deleted.txt" ;;
esac
exit 0
SH
chmod 755 "$T/bin/ssh" "$T/bin/scp" "$T/macbin/xcrun"

# "This machine": the real scripts and stand-ins for what they call.
cp "$top/scripts/mac-run.sh" "$top/scripts/mac-hold.sh" "$T/here/scripts/"
cat > "$T/here/scripts/mac-tests.sh" <<'SH'
#!/usr/bin/env bash
# A run that takes $HOME/stub.conf's SLEEP seconds and ends with its STATUS; a child process of
# its own stays behind it, as a simulator's test runner would.
cd "$(git rev-parse --show-toplevel)"
out="test-runs/$1"; mkdir -p "$out/xunit"
SLEEP=1; STATUS=0; [ -f "$HOME/stub.conf" ] && . "$HOME/stub.conf"
echo "00:00:00     0s start" > "$out/timings.txt"
sleep 100000 & echo $! > "$out/child.pid"
env | grep -E '^MUXWAY_(LIGHT|CONFIGS|DUO_POSES|TESTS)=' | sort > "$out/env.txt"
sleep "$SLEEP"
kill "$(cat "$out/child.pid")" 2>/dev/null
echo "00:00:0$SLEEP     ${SLEEP}s tests" >> "$out/timings.txt"
echo "$STATUS" > "$out/status"
exit "$STATUS"
SH
cat > "$T/here/scripts/test-hub.sh" <<'SH'
#!/usr/bin/env bash
[ "$1" = start ] && printf 'MUXWAY_HUB=http://127.0.0.1:1\nMUXWAY_TOKEN=synthetic\nHUB_PORT=1\n' > "$2/hub.env"
exit 0
SH
chmod 755 "$T/here/scripts/"*.sh
(
    cd "$T/here" && git init -q . && git add -A \
        && git -c user.name=selftest -c user.email=selftest@example.com commit -q -m selftest
) || { echo "the self-test could not make its repository" >&2; exit 1; }
git clone -q "$T/here" "$T/home/sources/muxway-ios"
clone="$T/home/sources/muxway-ios"

export MXW_T="$T" PATH="$T/bin:$PATH" MUXWAY_MAC=mac.example.com MUXWAY_MAC_POLL=1
unset MUXWAY_MAC_DIR MUXWAY_ONLY MUXWAY_TESTS MUXWAY_CONFIGS MUXWAY_COMPARE MUXWAY_DUO_POSES MUXWAY_MAC_LIGHT MUXWAY_MAC_PRIORITY MUXWAY_MAC_FREE_GIB MUXWAY_MAC_DEADLINE MUXWAY_MAC_XCODE_BETA

conf() { printf 'SLEEP=%s\nSTATUS=%s\n' "$1" "$2" > "$T/home/stub.conf"; }
mac_run() { # <id> [VAR=value…]: scripts/mac-run.sh for that run; sets $rc and $run
    local id=$1; shift
    run="$T/runs/$id"; mkdir -p "$run/xunit" "$run/logs"
    rc=0
    (cd "$T/here" && env "$@" scripts/mac-run.sh "$run" /bin/true) > "$run/out.txt" 2>&1 || rc=$?
}
alive() { kill -0 "$1" 2>/dev/null; }
failed=0; results=""
check() { # <name> <what went wrong, or nothing>
    if [ -z "$2" ]; then echo "ok   $1"; results="$results$1|\n"
    else echo "FAIL $1: $2"; failed=1; results="$results$1|$2\n"; fi
}
why=""
want() { # <condition's words> <command…>: notes the words when the command fails
    local words=$1; shift
    "$@" >/dev/null 2>&1 || why="${why:+$why; }$words"
}

# 1. A run that ends by itself: its status and its files come back, nothing stays there.
why=""; conf 2 0; mac_run t1
want "exit 0, was $rc" [ "$rc" = 0 ]
want "the status came back" [ "$(cat "$run/mac/status" 2>/dev/null)" = 0 ]
want "the run's directory is gone there" [ ! -e "$clone/test-runs/t1" ]
want "the lock is gone" [ ! -e "$clone/test-runs/.running" ]
want "it said what it would do" grep -q "The Mac half: configurations" "$run/out.txt"
check macRun_aRunComesBackWhole "$why"

# 2. A run's failure is the run's: status 1 comes back as 1.
why=""; conf 1 1; mac_run t2
want "exit 1, was $rc" [ "$rc" = 1 ]
want "the status came back" [ "$(cat "$run/mac/status" 2>/dev/null)" = 1 ]
check macRun_aFailedRunIsItsOwnFailure "$why"

# 3. While a run holds the Mac a second is refused, before the clone is touched.
why=""; conf 30 0
before=$(git -C "$clone" rev-parse HEAD)
ssh mac.example.com "cd sources/muxway-ios && scripts/mac-hold.sh start held" > "$T/held.txt" 2>&1
want "the first run started" grep -q started "$T/held.txt"
mac_run t3
want "exit 75, was $rc" [ "$rc" = 75 ]
want "it names the holder" grep -q "a run holds the Mac: held since" "$run/mac-not-run.txt"
want "the clone was not moved" [ "$(git -C "$clone" rev-parse HEAD)" = "$before" ]
want "nothing of the second run is there" [ ! -e "$clone/test-runs/t3" ]
want "the first run goes on" [ "$(ssh mac.example.com "cd sources/muxway-ios && scripts/mac-hold.sh status held")" != gone ]
ssh mac.example.com "cd sources/muxway-ios && scripts/mac-hold.sh stop held" >/dev/null 2>&1
rm -rf "$clone/test-runs/held"
check macRun_aSecondRunIsRefusedWhileOneHoldsTheMac "$why"

# 4. A lock whose process is gone does not hold the Mac.
why=""; conf 1 0
sleep 0 & gone=$!; wait "$gone"
mkdir -p "$clone/test-runs"; printf 'id=old\npid=%s\nsince=2026-01-01T00:00Z\n' "$gone" > "$clone/test-runs/.running"
mac_run t4
want "exit 0, was $rc" [ "$rc" = 0 ]
check macRun_aStaleLockIsCleared "$why"

# 5. No answer is not "nothing is running": the run is not started.
why=""; touch "$T/down"; mac_run t5; rm -f "$T/down"
want "exit 75, was $rc" [ "$rc" = 75 ]
want "it says the Mac did not say" grep -q "did not say" "$run/mac-not-run.txt"
check macRun_noAnswerStartsNothing "$why"

# 6. Questions that get no answer are asked again; the run is not lost.
why=""; conf 3 0; echo 3 > "$T/drop"; mac_run t6
want "exit 0, was $rc" [ "$rc" = 0 ]
want "the log counts the answers that failed" grep -q "no answer from the Mac (3 in a row)" "$run/logs/mac-run.log"
want "the status came back" [ "$(cat "$run/mac/status" 2>/dev/null)" = 0 ]
check macRun_aLostLinkLosesNothing "$why"

# 7. Past its deadline a run is ended: its processes and its simulators, nobody else's.
why=""; conf 300 0
sleep 100000 & bystander=$!; bystanders="$bystanders $bystander"
printf '== Devices ==\n-- iOS 27.2 --\n    muxway-t7-phone (11111111-1111-1111-1111-111111111111) (Booted)\n    muxway-t7-duo-open (22222222-2222-2222-2222-222222222222) (Shutdown)\n    muxway-other-phone (33333333-3333-3333-3333-333333333333) (Booted)\n    iPhone 18 Pro (44444444-4444-4444-4444-444444444444) (Shutdown)\n' > "$T/home/sims.txt"
rm -f "$T/home/deleted.txt"
mac_run t7 MUXWAY_MAC_DEADLINE=3
child=$(cat "$run/mac/child.pid" 2>/dev/null || echo 0)
want "exit 1, was $rc" [ "$rc" = 1 ]
want "the run's own child process is ended" [ "$child" -gt 1 ]
alive "$child" && why="${why:+$why; }the run's child process is still alive"
want "a process that is not the run's lives" alive "$bystander"
want "its two simulators were deleted" [ "$(sort "$T/home/deleted.txt" 2>/dev/null | tr '\n' ' ')" = "11111111-1111-1111-1111-111111111111 22222222-2222-2222-2222-222222222222 " ]
want "the lock is gone" [ ! -e "$clone/test-runs/.running" ]
want "the run says it met its deadline" [ -f "$run/mac-deadline.txt" ]
check macRun_theDeadlineEndsTheRunAndOnlyTheRun "$why"

# 8. Interrupted here, the run is ended there.
why=""; conf 300 0
run="$T/runs/t8"; mkdir -p "$run/xunit" "$run/logs"
(cd "$T/here" && exec scripts/mac-run.sh "$run" /bin/true) > "$run/out.txt" 2>&1 &
runner=$!
for _ in $(seq 1 40); do grep -q '^id=t8$' "$clone/test-runs/.running" 2>/dev/null && break; sleep 0.5; done
want "the run started" grep -q '^id=t8$' "$clone/test-runs/.running"
leader=$(sed -n 's/^pid=//p' "$clone/test-runs/.running" 2>/dev/null | tr -cd '0-9')
kill -TERM "$runner" 2>/dev/null; wait "$runner" 2>/dev/null
want "the lock is gone" [ ! -e "$clone/test-runs/.running" ]
[ -n "$leader" ] && alive "$leader" && why="${why:+$why; }the run still goes on there"
want "the bystander lives" alive "$bystander"
rm -rf "$clone/test-runs/t8"
check macRun_anInterruptHereEndsTheRunThere "$why"

# 9. Too little free space: no run, and nothing deleted.
why=""; conf 1 0; mac_run t9 MUXWAY_MAC_FREE_GIB=99999999
want "exit 75, was $rc" [ "$rc" = 75 ]
want "it says how much is free" grep -q "GiB free, under the 99999999" "$run/mac-not-run.txt"
want "no lock was left" [ ! -e "$clone/test-runs/.running" ]
check macRun_aFullDiskStartsNothing "$why"

# 10. The light run: one simulator, no pose, and it says so.
why=""; conf 1 0; mac_run t10 MUXWAY_MAC_LIGHT=1 MUXWAY_DUO_POSES=open,half MUXWAY_TESTS=testConnectingByTheForm
want "exit 0, was $rc" [ "$rc" = 0 ]
want "the Mac's script is told it is light" grep -q '^MUXWAY_LIGHT=1$' "$run/mac/env.txt"
want "one simulator" grep -q '^MUXWAY_CONFIGS=iphone$' "$run/mac/env.txt"
want "no pose" grep -q '^MUXWAY_DUO_POSES=$' "$run/mac/env.txt"
want "it says it is the light run" grep -q "the light run" "$run/out.txt"
check macRun_theLightRunIsOneSimulatorAndNoPose "$why"

# 11. A value that is not plain words is never put on the Mac's command line.
why=""; mac_run t11 "MUXWAY_TESTS=a'; touch $T/injected; '"
want "refused, exit 1, was $rc" [ "$rc" = 1 ]
want "nothing ran" [ ! -e "$T/injected" ]
check s19_macRun_aValueThatIsNotPlainWordsIsRefused "$why"

if [ -n "$xunit" ]; then
    {
        echo '<?xml version="1.0" encoding="UTF-8"?>'
        echo "<testsuite name=\"scripts\" tests=\"$(printf '%b' "$results" | grep -c '|')\" failures=\"$(printf '%b' "$results" | grep -c '|.')\">"
        printf '%b' "$results" | while IFS='|' read -r name what; do
            [ -n "$name" ] || continue
            echo "  <testcase classname=\"scripts.RunChecks\" name=\"$name\" time=\"0\">"
            [ -n "$what" ] && echo "    <failure message=\"$(printf '%s' "$what" | tr -d '"<>&' | cut -c1-300)\"/>"
            echo '  </testcase>'
        done
        echo '</testsuite>'
    } > "$xunit"
fi
exit "$failed"
