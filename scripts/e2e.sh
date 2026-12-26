#!/usr/bin/env bash
# The suite. Builds the hub from the core checkout, runs the protocol package's unit and
# end-to-end tests here in the pinned Swift container and, when the owner's Mac answers, the
# package's tests on macOS and the app's unit and UI tests on its simulators through a forwarded
# loopback port, iPhone Duo open and part-folded included. Writes test-runs/<id>/: summary.md,
# results.xml, logs/, the secret and privacy checks' results, and the UI run's screenshots.
#
# The Mac is part of every round when it is in reach, and never a reason to fail or to ask:
# it is probed over SSH with a short timeout, and when it is not named, does not answer, or
# has no Xcode with the hinge API, the run prints a WARNING naming what was skipped, writes
# the same into the summary, and carries on with its exit status untouched by the skip.
#   MUXWAY_CORE            checkout of the core repository (default: ../muxway)
#   MUXWAY_MAC             SSH destination of the Mac
#   MUXWAY_MAC_DIR         the clone there (default: sources/muxway-ios under the home)
#   MUXWAY_MAC_XCODE_BETA  the path there of an Xcode with the hinge API (27.3), for the poses
#   MUXWAY_DUO_POSES       the poses asked of the Mac (default: open,half; empty asks for none)
#   MUXWAY_UI=0            skip the Mac half even with a Mac in reach
#   MUXWAY_MAC_LIGHT=1     the light Mac half, for a Mac somebody is working on: the build, the
#                          app's unit tests and the UI tests MUXWAY_TESTS names, one simulator
# One run holds the Mac at a time; a round that finds it held warns and goes on without it
# (scripts/mac-run.sh, scripts/mac-hold.sh).
# The three MUXWAY_MAC* values are the owner's own and are in no tracked file: they come from
# the environment or, where it does not set them, from .env.mac at the top of the checkout
# (ignored by git; lines of NAME=value, read, never executed).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
for tool in go python3 docker git; do
    command -v "$tool" >/dev/null || { echo "the end-to-end tests need $tool" >&2; exit 1; }
done
core=${MUXWAY_CORE:-../muxway}
[ -f "$core/go.mod" ] || { echo "no muxway core checkout at $core (set MUXWAY_CORE)" >&2; exit 1; }

id="$(date -u +%Y%m%d-%H%M%S)-$(git rev-parse --short HEAD)"
run="$PWD/test-runs/$id"
mkdir -p "$run/logs" "$run/xunit" "$run/bin"
(cd "$core" && CGO_ENABLED=0 go build -o "$run/bin/muxway" ./cmd/muxway)
{ echo "core $(git -C "$core" rev-parse --short HEAD 2>/dev/null || echo "not a git checkout")"; echo "swift $(cat .swift-version) (container, linux)"; uname -sm; } > "$run/environment.txt"

status=0
MUXWAY_BIN="$run/bin/muxway" MUXWAY_RUN_DIR="$run" scripts/swift.sh test > "$run/logs/swift-linux.log" 2>&1 || status=$?
# The toolchain's --xunit-output leaves XCTest out: the results are read from the log.
python3 -I scripts/xctest-log-junit.py linux "$run/logs/swift-linux.log" "$run/xunit/package-linux.xml" || status=1

# The scripts that start, watch and end the Mac half, tested without a Mac.
scripts/mac-run-selftest.sh "$run/xunit/scripts.xml" > "$run/logs/mac-run-selftest.log" 2>&1 || status=1

# The Mac's own values: the environment's, else .env.mac's.
for name in MUXWAY_MAC MUXWAY_MAC_DIR MUXWAY_MAC_XCODE_BETA; do
    if [ -z "${!name:-}" ] && [ -f .env.mac ]; then
        value=$(sed -n "s/^$name=//p" .env.mac | head -1)
        [ -n "$value" ] && export "$name=$value"
    fi
done
export MUXWAY_DUO_POSES="${MUXWAY_DUO_POSES-open,half}"
all_of_it="the app, the watch app and the UI tests (iPhone, folded iPhone Duo) were neither built nor run here, and iPhone Duo open and part-folded were not run"
# Why the Mac half does not run, or nothing. The destination itself is never printed.
mac_skip=""
if [ "${MUXWAY_UI:-1}" != 1 ]; then
    mac_skip="MUXWAY_UI=0 asked for no Mac half"
elif [ -z "${MUXWAY_MAC:-}" ]; then
    mac_skip="no Mac is named for this run (MUXWAY_MAC, or .env.mac)"
elif ! timeout 20 ssh -o BatchMode=yes -o ConnectTimeout=8 "$MUXWAY_MAC" true >/dev/null 2>&1; then
    mac_skip="the Mac did not answer over SSH within its timeout"
fi
if [ -z "$mac_skip" ]; then
    command -v tmux >/dev/null || { echo "the Mac half needs tmux here, for the throwaway hub" >&2; exit 1; }
    mac_rc=0
    scripts/mac-run.sh "$run" "$run/bin/muxway" || mac_rc=$?
    if [ "$mac_rc" = 75 ]; then
        # Not started: another run holds the Mac, it did not say, or its disk is nearly full.
        # Like a Mac that does not answer, that is a warning and never the round's failure.
        mac_skip=$(cat "$run/mac-not-run.txt" 2>/dev/null || echo "the Mac half was not started")
    else
        status=$(( status > mac_rc ? status : mac_rc ))
    fi
fi
if [ -z "$mac_skip" ]; then
    [ -f "$run/mac-deadline.txt" ] && echo "WARNING: the Mac half was $(cat "$run/mac-deadline.txt")" >> "$run/mac-warnings.txt"
    [ -f "$run/mac/ui-skipped.txt" ] && cp "$run/mac/ui-skipped.txt" "$run/ui-skipped.txt"
    echo "The Mac half: ran" > "$run/mac-status.txt"
    if [ -f "$run/mac/duo-open-skipped.txt" ]; then
        echo "WARNING: iPhone Duo open and part-folded: $(cat "$run/mac/duo-open-skipped.txt")" >> "$run/mac-status.txt"
    elif [ -f "$run/mac/xunit/duo-open.xml" ] || [ -f "$run/mac/xunit/duo-half.xml" ]; then
        poses=""
        [ -f "$run/mac/xunit/duo-open.xml" ] && poses="open"
        [ -f "$run/mac/xunit/duo-half.xml" ] && poses="${poses:+$poses and }part-folded"
        echo "iPhone Duo in a pose: ran ($poses)" >> "$run/mac-status.txt"
    else
        echo "WARNING: iPhone Duo open and part-folded: not run (no result of either is in the run; see logs/mac-run.log)" >> "$run/mac-status.txt"
    fi
else
    echo "skipped: $mac_skip; $all_of_it" > "$run/ui-skipped.txt"
    echo "WARNING: the Mac half was skipped: $mac_skip; $all_of_it" > "$run/mac-status.txt"
fi
[ -f "$run/mac-warnings.txt" ] && cat "$run/mac-warnings.txt" >> "$run/mac-status.txt"
cat "$run/mac-status.txt"

rm -f "${run:?}/bin/muxway"
rmdir "${run:?}/bin" 2>/dev/null || true
# s14 and s16: no secret of the run and nothing of the Mac in anything the run wrote.
python3 -I scripts/check-run.py "$run" || status=1
python3 -I scripts/junit-report.py "$run" "$run/xunit" || status=1
sed -n 3p "$run/summary.md"
echo "run directory: test-runs/$id"
exit "$status"
