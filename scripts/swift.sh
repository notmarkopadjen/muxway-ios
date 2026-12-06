#!/usr/bin/env bash
# Runs `swift` for the protocol package: the machine's own toolchain when it has one (a Mac),
# else the official container image, pinned by digest to the version in .swift-version.
#   scripts/swift.sh test            in Packages/MuxwayProtocol
# The container sees the repository, MUXWAY_BIN's directory and the run directory, and the
# host's network, so the end-to-end suite reaches a hub on loopback and tmux on the host.
set -euo pipefail
root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
if command -v swift >/dev/null 2>&1; then
    cd "$root/Packages/MuxwayProtocol"
    exec swift "$@"
fi
image="swift:6.4.2@sha256:0384f00cf80f81064a907c249a0ad56a1648906f65075a95b1827e88de666e21"
command -v docker >/dev/null || { echo "neither swift nor docker is installed" >&2; exit 1; }
args=(--rm --network host -v "$root:$root" -w "$root/Packages/MuxwayProtocol" -e HOME=/tmp)
[ -n "${MUXWAY_RUN_DIR:-}" ] && args+=(-v "$MUXWAY_RUN_DIR:$MUXWAY_RUN_DIR" -e "MUXWAY_RUN_DIR=$MUXWAY_RUN_DIR")
[ -n "${MUXWAY_E2E:-}" ] && args+=(-e "MUXWAY_E2E=$MUXWAY_E2E")
for v in MUXWAY_HUB MUXWAY_FIXTURES; do [ -n "${!v:-}" ] && args+=(-e "$v=${!v}"); done
exec docker run "${args[@]}" "$image" swift "$@"
