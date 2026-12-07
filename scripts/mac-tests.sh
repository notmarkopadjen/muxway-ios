#!/usr/bin/env bash
# Runs ON A MAC, in the clone: on the owner's, started over SSH by scripts/mac-run.sh, and on
# GitHub's hosted macOS runner, started by .github/workflows/mac.yml. Builds everything
# unsigned for the simulator and runs the tests there:
#   the protocol package's tests on macOS, the app's unit tests, and the UI tests on an iPhone
#   and an iPhone Duo simulator this run creates and deletes.
# It installs nothing, downloads nothing and changes no setting. Output goes to
# test-runs/<id>/ in the clone, with the account's home path and the machine's names replaced.
#   scripts/mac-tests.sh <id>
# MUXWAY_HUB and MUXWAY_TOKEN, when test-runs/<id>/hub.env holds them, point one UI test at the
# throwaway hub behind the forwarded loopback port. MUXWAY_ONLY=build stops after the build;
# MUXWAY_ONLY=hub runs only the test that needs that hub, on the iPhone simulator;
# MUXWAY_ONLY=open only the open configuration.
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
id=${1:?run id}
out="$PWD/test-runs/$id"
mkdir -p "$out/logs" "$out/screens" "$out/xunit"
status=0

note() { printf '%s\n' "$*" >> "$out/environment-mac.txt"; }
{ sw_vers -productName; sw_vers -productVersion; xcodebuild -version | tr '\n' ' '; echo; swift --version 2>&1 | head -1; uname -m; } > "$out/environment-mac.txt" 2>&1

# The run's hub, if one is in reach: read from a file so the token is on no command line.
hub=""; token=""
if [ -f "$out/hub.env" ]; then
    hub=$(sed -n 's/^MUXWAY_HUB=//p' "$out/hub.env"); token=$(sed -n 's/^MUXWAY_TOKEN=//p' "$out/hub.env")
    rm -f "$out/hub.env"
fi

scripts/xcodegen.sh > "$out/logs/xcodegen.log" 2>&1 || { echo "xcodegen failed" >> "$out/logs/xcodegen.log"; status=1; }

# 1. The package on macOS: Apple's URLSession is another implementation than Linux's.
if [ "${MUXWAY_ONLY:-}" != hub ] && [ "${MUXWAY_ONLY:-}" != open ]; then
    (cd Packages/MuxwayProtocol && swift test) > "$out/logs/swift-macos.log" 2>&1 || status=1
    # This toolchain's --xunit-output leaves XCTest out: the results are read from the log.
    python3 scripts/xctest-log-junit.py macos "$out/logs/swift-macos.log" "$out/xunit/package-macos.xml" || status=1
fi

# 2. Simulators of this run's own.
# The simulators' device types: an ordinary iPhone (iPhone 18 Pro, which the owner's Mac and
# GitHub's hosted image both have) and iPhone Duo. MUXWAY_PHONE_TYPE and MUXWAY_DUO_TYPE name others.
phone_type=${MUXWAY_PHONE_TYPE:-iPhone-18-Pro}
duo_type=${MUXWAY_DUO_TYPE:-iPhone-Duo}
runtime=$(xcrun simctl list runtimes | sed -n 's/^iOS 27.* - \(com\.apple\.CoreSimulator\.SimRuntime\.iOS-27-[0-9]*\)$/\1/p' | tail -1)
duo_runtime=$(xcrun simctl list runtimes | sed -n 's/.* - \(com\.apple\.CoreSimulator\.SimRuntime\.iOS-27-[0-9]*-iPhone[0-9-]*\)$/\1/p' | tail -1)
[ -n "$duo_runtime" ] || duo_runtime=$runtime
phone=""; duo=""
cleanup() {
    for d in "$phone" "$duo"; do
        [ -n "$d" ] && { xcrun simctl shutdown "$d" >/dev/null 2>&1; xcrun simctl delete "$d" >/dev/null 2>&1; }
    done
}
trap cleanup EXIT
if [ -z "$runtime" ]; then
    echo "skipped: no iOS 27 simulator runtime on this Mac" > "$out/ui-skipped.txt"
else
    phone=$(xcrun simctl create "muxway-$id-phone" "com.apple.CoreSimulator.SimDeviceType.$phone_type" "$runtime" 2>>"$out/logs/simctl.log")
    duo=$(xcrun simctl create "muxway-$id-duo" "com.apple.CoreSimulator.SimDeviceType.$duo_type" "$duo_runtime" 2>>"$out/logs/simctl.log")
    note "simulators: $phone_type ($runtime), $duo_type ($duo_runtime)"
fi

derived="$PWD/build/DerivedData"
build() {
    xcodebuild build-for-testing -project Muxway.xcodeproj -scheme Muxway -configuration Debug \
        -destination "generic/platform=iOS Simulator" -derivedDataPath "$derived" \
        CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- > "$out/logs/xcodebuild-build.log" 2>&1
}
build || { status=1; grep -E "error:|BUILD" "$out/logs/xcodebuild-build.log" | sort -u | head -60 > "$out/logs/build-errors.txt"; }

# The watch app and its widgets are built for the watch simulator's SDK; they run only where a
# watchOS 27 runtime is installed.
xcodebuild build -project Muxway.xcodeproj -scheme MuxwayWatch -configuration Debug \
    -destination "generic/platform=watchOS Simulator" -derivedDataPath "$derived" \
    CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- > "$out/logs/xcodebuild-watch.log" 2>&1 \
    || { status=1; grep -E "error:|BUILD" "$out/logs/xcodebuild-watch.log" | sort -u | head -60 > "$out/logs/watch-build-errors.txt"; }

run_tests() { # <name> <device id> <extra xcodebuild arguments...>
    local name=$1 device=$2; shift 2
    [ -n "$device" ] || return 0
    local result="$out/$name.xcresult"
    # Booted and settled first: a simulator's first boot takes minutes (iPhone Duo's most of
    # all), and a test runner started into it gives up waiting for the accessibility service.
    xcrun simctl boot "$device" >/dev/null 2>&1
    xcrun simctl bootstatus "$device" -b >> "$out/logs/simctl.log" 2>&1
    sleep 20
    TEST_RUNNER_MUXWAY_SHOTS="$out/screens/$name" TEST_RUNNER_MUXWAY_HUB="$hub" TEST_RUNNER_MUXWAY_TOKEN="$token" TEST_RUNNER_MUXWAY_CONFIG="$name" \
    xcodebuild test-without-building -project Muxway.xcodeproj -scheme Muxway -configuration Debug \
        -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$derived" -resultBundlePath "$result" \
        -parallel-testing-enabled NO "$@" > "$out/logs/xcodebuild-test-$name.log" 2>&1 || status=1
    # The result as JUnit XML, for the run's one results.xml.
    xcrun xcresulttool get test-results tests --path "$result" > "$out/logs/$name-tests.json" 2>/dev/null \
        && python3 scripts/xcresult-junit.py "$name" "$out/logs/$name-tests.json" "$out/xunit/$name.xml" || status=1
    xcrun simctl spawn "$device" log show --last 30m --predicate 'process == "Muxway"' --style compact > "$out/logs/console-$name.log" 2>/dev/null
    # The kept open simulator is never shut down: its pose would be lost.
    [ "$name" = duo-open ] || xcrun simctl shutdown "$device" >/dev/null 2>&1
    rm -rf "${result:?}"
}
if [ "${MUXWAY_ONLY:-}" = hub ] && [ -n "$runtime" ] && [ ! -s "$out/logs/build-errors.txt" ]; then
    # Only the one test that needs the run's throwaway hub, on the iPhone simulator.
    run_tests iphone "$phone" -only-testing:MuxwayUITests/FlowTests/testReadingAndTypingAgainstTheThrowawayHub
elif [ "${MUXWAY_ONLY:-}" != build ] && [ "${MUXWAY_ONLY:-}" != open ] && [ -n "$runtime" ] && [ ! -s "$out/logs/build-errors.txt" ]; then
    run_tests iphone "$phone"
    run_tests duo "$duo" -skip-testing:MuxwayTests
fi

# The third configuration, iPhone Duo OPEN: the app's main one. No command opens the simulator's
# hinge, so it runs only on a kept simulator named muxway-duo-open that someone opened by hand
# and left booted. It is never created, shut down or deleted here, and a run on it counts only
# if the inner display was the active one before and after.
open_active() {
    # Into a variable first: under pipefail a grep that stops reading early fails the pipeline.
    local said
    said=$(xcrun devicectl device info displays --device "$1" 2>/dev/null || true)
    case "$said" in *"LCD-1 (active)"*) return 0 ;; *) return 1 ;; esac
}
open_id=$(xcrun simctl list devices | grep "muxway-duo-open" | grep "(Booted)" | grep -oE "[0-9A-F-]{36}" | head -1)
if [ "${MUXWAY_ONLY:-}" = build ] || [ "${MUXWAY_ONLY:-}" = hub ] || [ -s "$out/logs/build-errors.txt" ]; then
    :
elif [ -n "$open_id" ] && open_active "$open_id"; then
    run_tests duo-open "$open_id" -skip-testing:MuxwayTests
    if open_active "$open_id"; then
        note "duo-open: ran on the kept simulator, the inner display active before and after"
    else
        note "duo-open INVALID: the inner display was no longer the active one after the run"
        echo "duo-open invalid: the pose changed during the run; its results are not the open configuration's" > "$out/duo-open-invalid.txt"
        rm -f "$out/xunit/duo-open.xml"
        status=1
    fi
else
    note "duo-open skipped: the kept simulator is not booted and open"
    echo "duo-open skipped: the kept simulator is not booted and open" > "$out/duo-open-skipped.txt"
fi

# The account's home path and the machine's names never leave the Mac: replaced in every text
# file of the run before it is copied back.
names=$( { id -un; hostname -s; hostname; scutil --get ComputerName; scutil --get LocalHostName; } 2>/dev/null | awk 'length > 2' | sort -u)
find "$out" -type f \( -name '*.log' -o -name '*.txt' -o -name '*.xml' -o -name '*.json' \) | while read -r f; do
    sed -i '' -e "s#$HOME#~#g" "$f"
    printf '%s\n' "$names" | while read -r n; do
        [ -n "$n" ] && sed -i '' -e "s#$(printf '%s' "$n" | sed 's/[][\\.*^$#]/\\&/g')#mac#g" "$f"
    done
done
echo "$status" > "$out/status"
exit "$status"
