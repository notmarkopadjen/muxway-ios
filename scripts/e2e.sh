#!/usr/bin/env bash
# The suite. Builds the hub from the core checkout, runs the protocol package's unit and
# end-to-end tests here in the pinned Swift container and, when MUXWAY_MAC names the Mac, the
# package's tests on macOS and the app's unit and UI tests on its simulators through a forwarded
# loopback port. Writes test-runs/<id>/: summary.md, results.xml, logs/, the secret and
# privacy checks' results, and the UI run's screenshots.
#   MUXWAY_CORE  checkout of the core repository (default: ../muxway)
#   MUXWAY_MAC   SSH destination of the Mac; without it the Mac half is skipped and said so
#   MUXWAY_UI=0  skip the Mac half even with MUXWAY_MAC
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

if [ -n "${MUXWAY_MAC:-}" ] && [ "${MUXWAY_UI:-1}" = 1 ]; then
    command -v tmux >/dev/null || { echo "the Mac half needs tmux here, for the throwaway hub" >&2; exit 1; }
    scripts/mac-run.sh "$run" "$run/bin/muxway" || status=$?
    [ -f "$run/mac/ui-skipped.txt" ] && cp "$run/mac/ui-skipped.txt" "$run/ui-skipped.txt"
else
    echo "skipped: no Mac in reach of this run (MUXWAY_MAC is not set); the app, the watch app and the UI tests were neither built nor run" > "$run/ui-skipped.txt"
fi

rm -f "${run:?}/bin/muxway"
rmdir "${run:?}/bin" 2>/dev/null || true
# s14 and s16: no secret of the run and nothing of the Mac in anything the run wrote.
python3 -I scripts/check-run.py "$run" || status=1
python3 -I scripts/junit-report.py "$run" "$run/xunit" || status=1
sed -n 3p "$run/summary.md"
echo "run directory: test-runs/$id"
exit "$status"
