#!/usr/bin/env bash
# Generates Muxway.xcodeproj from project.yml with XcodeGen, built from its pinned source with
# the machine's own Swift into tools/ inside this clone (ignored by git). Nothing is installed
# on the machine. Runs on a Mac only.
#   scripts/xcodegen.sh            build the tool if needed, then generate
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
version=2.49.0
commit=45ad520d50c26f42b0f4e823e8dd5e18e3ae27c9
src=tools/XcodeGen
bin=$src/.build/release/xcodegen
if [ ! -x "$bin" ]; then
    mkdir -p tools
    if [ ! -d "$src/.git" ]; then
        git clone --quiet --depth 1 --branch "$version" https://github.com/yonaskolb/XcodeGen.git "$src"
    fi
    got=$(git -C "$src" rev-parse HEAD)
    [ "$got" = "$commit" ] || { echo "XcodeGen $version is $got, not the pinned $commit" >&2; exit 1; }
    (cd "$src" && swift build -c release --product xcodegen 2>&1 | tail -3)
fi
"$bin" generate --spec project.yml --quiet
echo "generated Muxway.xcodeproj with XcodeGen $version"
