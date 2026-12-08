#!/usr/bin/env bash
# Runs `swift` for the protocol package: the machine's own toolchain when it has one (a Mac),
# else the official container image, pinned by digest to the version in .swift-version.
#   scripts/swift.sh test            in Packages/MuxwayProtocol
# With MUXWAY_BIN set (the core's binary, for the end-to-end suite) the container is the same
# image with tmux and git added (scripts/swift-e2e.Dockerfile), and sees the binary and the
# run directory. The suite's hub and tmux live inside the container and end with it.
set -euo pipefail
root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
if command -v swift >/dev/null 2>&1; then
    cd "$root/Packages/MuxwayProtocol"
    exec swift "$@"
fi
image="swift:6.4.2@sha256:0384f00cf80f81064a907c249a0ad56a1648906f65075a95b1827e88de666e21"
command -v docker >/dev/null || { echo "neither swift nor docker is installed" >&2; exit 1; }
args=(--rm -v "$root:$root" -w "$root/Packages/MuxwayProtocol" -e HOME=/tmp)
if [ -n "${MUXWAY_BIN:-}" ]; then
    image=muxway-ios-swift-e2e:6.4.2
    docker image inspect "$image" >/dev/null 2>&1 || docker build -q -t "$image" -f "$root/scripts/swift-e2e.Dockerfile" "$root/scripts" >/dev/null
    bin_dir=$(dirname "$MUXWAY_BIN")
    args+=(-v "$bin_dir:$bin_dir:ro" -e "MUXWAY_BIN=$MUXWAY_BIN")
fi
if [ -n "${MUXWAY_RUN_DIR:-}" ]; then
    args+=(-v "$MUXWAY_RUN_DIR:$MUXWAY_RUN_DIR" -e "MUXWAY_RUN_DIR=$MUXWAY_RUN_DIR")
fi
# A deadline inside the container, so a suite that hangs ends with its container and its hub,
# agent and tmux with it: MUXWAY_SWIFT_TIMEOUT seconds, 25 minutes unless said otherwise.
exec docker run "${args[@]}" "$image" timeout -k 10 "${MUXWAY_SWIFT_TIMEOUT:-1500}" swift "$@"
