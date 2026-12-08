#!/usr/bin/env bash
# The Mac half of a run, started from this machine over SSH: the commit under test goes to the
# clone on the Mac as a git bundle (never through GitHub), a throwaway hub is started here and
# its loopback port forwarded for the length of the run, scripts/mac-tests.sh runs there, and
# its scrubbed output is copied back into <run directory>/mac.
#   scripts/mac-run.sh <run directory> <core binary>
# MUXWAY_MAC is the SSH destination; it is the owner's own and is read from the environment
# only. MUXWAY_MAC_XCODE_BETA is the path, on the Mac, of an Xcode with the hinge API, for the
# open and part-folded configurations (see scripts/mac-tests.sh). MUXWAY_ONLY, MUXWAY_TESTS,
# MUXWAY_CONFIGS and MUXWAY_COMPARE are handed to that script as they are. MUXWAY_MAC_DIR is the clone there (default: sources/muxway-ios under the account's home).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
run=${1:?run directory}; bin=${2:?core binary}
mac=${MUXWAY_MAC:?the SSH destination of the Mac}
clone=${MUXWAY_MAC_DIR:-sources/muxway-ios}
id=$(basename "$run")
case "$id" in *[!A-Za-z0-9-]*|"") echo "not a run id: $id" >&2; exit 1 ;; esac
commit=$(git rev-parse HEAD)
ssh_opts=(-o ConnectTimeout=20 -o ServerAliveInterval=15 -o ServerAliveCountMax=8)

bundle=$(mktemp "${TMPDIR:-/tmp}/muxway-ios-XXXXXX.bundle")
trap 'rm -f "${bundle:?}"; scripts/test-hub.sh stop "$run" >/dev/null 2>&1 || true' EXIT
git bundle create "$bundle" HEAD >/dev/null 2>&1
scp -q "${ssh_opts[@]}" "$bundle" "$mac:/tmp/muxway-ios-$id.bundle"
# The clone is moved to the commit under test; nothing else on the Mac is touched.
ssh "${ssh_opts[@]}" "$mac" "set -e; cd '$clone'; git fetch -q '/tmp/muxway-ios-$id.bundle' HEAD; git checkout -q --detach '$commit'; rm -f '/tmp/muxway-ios-$id.bundle'; mkdir -p 'test-runs/$id'"

scripts/test-hub.sh start "$run" "$bin"
port=$(sed -n 's/^HUB_PORT=//p' "$run/hub.env")
scp -q "${ssh_opts[@]}" "$run/hub.env" "$mac:$clone/test-runs/$id/hub.env"

status=0
# -R binds the Mac's loopback only; the simulator shares it, so the app under test reaches the
# hub here at http://127.0.0.1:<port>, which a debug build alone accepts.
ssh "${ssh_opts[@]}" -o ExitOnForwardFailure=yes -R "127.0.0.1:$port:127.0.0.1:$port" "$mac" \
    "cd '$clone' && MUXWAY_ONLY='${MUXWAY_ONLY:-}' MUXWAY_TESTS='${MUXWAY_TESTS:-}' MUXWAY_CONFIGS='${MUXWAY_CONFIGS:-}' MUXWAY_COMPARE='${MUXWAY_COMPARE:-}' MUXWAY_DUO_POSES='${MUXWAY_DUO_POSES:-}' MUXWAY_XCODE_BETA=\"${MUXWAY_MAC_XCODE_BETA:-}\" scripts/mac-tests.sh '$id'" > "$run/logs/mac-run.log" 2>&1 || status=$?
scripts/test-hub.sh stop "$run"

mkdir -p "$run/mac"
scp -q -r "${ssh_opts[@]}" "$mac:$clone/test-runs/$id/." "$run/mac/" || status=1
# Only this run's own directory in the clone is removed, by its checked id.
ssh "${ssh_opts[@]}" "$mac" "cd '$clone/test-runs' && rm -rf './$id'" || true
[ -d "$run/mac/xunit" ] && cp "$run/mac/xunit/"*.xml "$run/xunit/" 2>/dev/null || true
[ -f "$run/mac/environment-mac.txt" ] && cat "$run/mac/environment-mac.txt" >> "$run/environment.txt"
exit "$status"
