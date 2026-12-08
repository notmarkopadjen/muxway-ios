#!/usr/bin/env bash
# Runs ON THE MAC, in the clone. The proof that a script can open and close an iPhone Duo
# simulator with Apple's own API, `XCUIDevice.hinge`, which the Xcode 27.3 SDK adds: a simulator
# this script creates and boots (folded), a UI test that sets the hinge, and after each step the
# displays' state and a capture of both displays, taken from outside the test.
#   MUXWAY_XCODE_BETA=<path to the Xcode with the hinge API> scripts/mac-hinge-proof.sh <id>
# The system's selected Xcode is not changed: the other Xcode is used through DEVELOPER_DIR for
# this script's own commands. Output: test-runs/<id>/hinge/.
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
id=${1:?run id}
case "$id" in *[!A-Za-z0-9-]*|"") echo "not a run id: $id" >&2; exit 1 ;; esac
beta=${MUXWAY_XCODE_BETA:?the path of an Xcode whose SDK has XCUIDevice.hinge}
[ -d "$beta/Contents/Developer" ] || { echo "no Xcode at MUXWAY_XCODE_BETA" >&2; exit 1; }
export DEVELOPER_DIR="$beta/Contents/Developer"
out="$PWD/test-runs/$id/hinge"
mkdir -p "$out"
{ xcodebuild -version | tr '\n' ' '; echo; } > "$out/environment.txt"

scripts/xcodegen.sh > "$out/xcodegen.log" 2>&1
derived="$PWD/build/DerivedDataBeta"
xcodebuild build-for-testing -project Muxway.xcodeproj -scheme Muxway -configuration Debug \
    -destination "generic/platform=iOS Simulator" -derivedDataPath "$derived" \
    MUXWAY_BUNDLE_ID=com.example.muxway MUXWAY_APP_GROUP=group.com.example.muxway DEVELOPMENT_TEAM=ABCDE12345 CODE_SIGN_STYLE=Manual \
    PROVISIONING_PROFILE_SPECIFIER= CURRENT_PROJECT_VERSION=1 CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- > "$out/build.log" 2>&1 \
    || { grep -E "error:|BUILD" "$out/build.log" | sort -u | head -40 > "$out/build-errors.txt"; echo "build failed"; exit 1; }

# The newest runtime an iPhone Duo can be created on: MUXWAY_HINGE_RUNTIME names one, else every
# iOS 27 runtime is tried from the newest down (the hinge API needs the simulator's side too:
# the 27.2 runtime answers "Getting hinge angle is unsupported on this device").
dev=""; runtime=""
for candidate in ${MUXWAY_HINGE_RUNTIME:-$(xcrun simctl list runtimes | sed -n 's/.* - \(com\.apple\.CoreSimulator\.SimRuntime\.iOS-27-[0-9A-Za-z-]*\)$/\1/p' | sort -r)}; do
    dev=$(xcrun simctl create "muxway-$id-hinge" com.apple.CoreSimulator.SimDeviceType.iPhone-Duo "$candidate" 2>>"$out/create.log") && { runtime=$candidate; break; }
    dev=""
done
[ -n "$dev" ] || { echo "no runtime an iPhone Duo simulator can be created on"; cat "$out/create.log"; exit 1; }
echo "runtime $runtime" >> "$out/environment.txt"
trap 'xcrun simctl shutdown "$dev" >/dev/null 2>&1; xcrun simctl delete "$dev" >/dev/null 2>&1' EXIT
xcrun simctl boot "$dev" >/dev/null 2>&1
xcrun simctl bootstatus "$dev" -b > "$out/boot.log" 2>&1
sleep 20
app="$derived/Build/Products/Debug-iphonesimulator/Muxway.app"
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
xcrun simctl install "$dev" "$app"

look() { # <name>: the displays' state and a capture of each, with the app in front
    local name=$1 said
    xcrun simctl launch "$dev" "$bundle" -fixture demo -screen tiles >/dev/null 2>&1
    sleep 5
    said=$(xcrun devicectl device info displays --device "$dev" 2>/dev/null || true)
    printf '%s\n' "$said" | grep -E "^.*[0-9]: LCD|active:|Main display" > "$out/$name-displays.txt"
    xcrun simctl io "$dev" screenshot --display=1 "$out/$name-outer.png" >/dev/null 2>&1 || echo "no outer capture" >> "$out/$name-displays.txt"
    xcrun simctl io "$dev" screenshot --display=3 "$out/$name-inner.png" >/dev/null 2>&1 || echo "no inner capture" >> "$out/$name-displays.txt"
}
step() { # <open|half|closed>
    TEST_RUNNER_MUXWAY_HINGE="$1" TEST_RUNNER_MUXWAY_SHOTS="$out" \
    xcodebuild test-without-building -project Muxway.xcodeproj -scheme Muxway -configuration Debug \
        -destination "platform=iOS Simulator,id=$dev" -derivedDataPath "$derived" -parallel-testing-enabled NO \
        MUXWAY_BUNDLE_ID=com.example.muxway MUXWAY_APP_GROUP=group.com.example.muxway DEVELOPMENT_TEAM=ABCDE12345 \
        CODE_SIGN_STYLE=Manual PROVISIONING_PROFILE_SPECIFIER= CURRENT_PROJECT_VERSION=1 \
        -only-testing:MuxwayUITests/FlowTests/testHingeStep > "$out/test-$1.log" 2>&1
    echo "step $1: xcodebuild exit $?" >> "$out/steps.txt"
    grep -E "error:|XCTSkip|skipped|passed|failed" "$out/test-$1.log" | grep -i "testHingeStep" | tail -3 >> "$out/steps.txt"
}

look 1-closed
step open
look 2-open
step closed
look 3-closed
step half
look 4-half
step closed
cat "$out/steps.txt"
