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
# MUXWAY_ONLY=open only the open and part-folded configurations. MUXWAY_TESTS=<name>,<name>
# runs only those tests of FlowTests, in every configuration the run has.
# MUXWAY_CONFIGS=<name>,<name> names what the run does of `package` (the packages' tests on
# macOS), `watch` (the watch app's build), `iphone` and `duo` (the UI tests on each simulator);
# unset, all four. The hosted workflow runs the two simulators as two jobs with it.
# MUXWAY_COMPARE=1 adds the iPhone and the folded Duo on the newer runtime (iphone-27-3,
# duo-27-3) to a run that has the poses: off by default, since two rounds showed no difference.
# MUXWAY_LIGHT=1 (scripts/mac-run.sh sets it for MUXWAY_MAC_LIGHT=1) runs the app's unit tests and
# the UI tests MUXWAY_TESTS names, and nothing else of the tests.
# MUXWAY_SYSLOG=1 keeps the simulators' system log about the app (logs/system-<name>.log),
# in a run without a hub only.
# The hosted workflow splits a run over several jobs (.github/workflows/mac.yml):
# MUXWAY_ONLY=boot creates the simulators of MUXWAY_CONFIGS, starts booting them in the
# background and ends at once, leaving them for the same run id's next call (sims.env); the app
# built elsewhere is meanwhile put in place. MUXWAY_PREBUILT=1 builds nothing and uses the products
# under build/DerivedData. MUXWAY_SHARD=<k>/<n> runs shard k of n of the UI tests
# (scripts/ui-shards.py), the app's unit tests with shard 1. MUXWAY_SMOKE=1 runs only the smoke
# subset of the UI tests (scripts/ui-smoke.txt) and the app's unit tests, whatever the shard.
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
id=${1:?run id}
out="$PWD/test-runs/$id"
mkdir -p "$out/logs" "$out/screens" "$out/xunit"
status=0

note() { printf '%s\n' "$*" >> "$out/environment-mac.txt"; }
# Where a run's time goes, one line per step with the clock and the seconds since the start, in
# timings.txt: the hosted step has a time limit, and its log says nothing until the end.
started=$(date +%s)
stamp() { printf '%s %5ss %s\n' "$(date -u +%H:%M:%S)" "$(( $(date +%s) - started ))" "$*" >> "$out/timings.txt"; }
stamp "start"
{ sw_vers -productName; sw_vers -productVersion; xcodebuild -version | tr '\n' ' '; echo; swift --version 2>&1 | head -1; uname -m; } > "$out/environment-mac.txt" 2>&1

# The run's hub, if one is in reach: read from a file so the token is on no command line.
hub=""; token=""
if [ -f "$out/hub.env" ]; then
    hub=$(sed -n 's/^MUXWAY_HUB=//p' "$out/hub.env"); token=$(sed -n 's/^MUXWAY_TOKEN=//p' "$out/hub.env")
    rm -f "$out/hub.env"
fi

configs=${MUXWAY_CONFIGS:-package,watch,iphone,duo}
for c in ${configs//,/ }; do
    case "$c" in package|watch|iphone|duo) ;; *) echo "not a configuration: $c (package, watch, iphone, duo)" >&2; exit 1 ;; esac
done
want() { case ",$configs," in *",$1,"*) return 0 ;; esac; return 1; }
boot_only=""; [ "${MUXWAY_ONLY:-}" = boot ] && boot_only=1
shard_tag=""
if [ -n "${MUXWAY_SHARD:-}" ]; then
    case "$MUXWAY_SHARD" in [1-9]/[1-9]) ;; *) echo "not a shard: $MUXWAY_SHARD (k/n)" >&2; exit 1 ;; esac
    shard_tag="-shard${MUXWAY_SHARD%/*}"
fi

if [ -z "$boot_only" ]; then
    scripts/xcodegen.sh > "$out/logs/xcodegen.log" 2>&1 || { echo "xcodegen failed" >> "$out/logs/xcodegen.log"; status=1; }
    stamp "xcodegen"
fi

# 1. The package on macOS: Apple's URLSession is another implementation than Linux's.
if want package && [ -z "$boot_only" ] && [ "${MUXWAY_ONLY:-}" != hub ] && [ "${MUXWAY_ONLY:-}" != open ]; then
    (cd Packages/MuxwayProtocol && swift test) > "$out/logs/swift-macos.log" 2>&1 || status=1
    # This toolchain's --xunit-output leaves XCTest out: the results are read from the log.
    python3 scripts/xctest-log-junit.py macos "$out/logs/swift-macos.log" "$out/xunit/package-macos.xml" || status=1
    stamp "package tests on macOS"
fi

# 2. Simulators of this run's own.
# The simulators' device types: an ordinary iPhone (iPhone 18 Pro, which the owner's Mac and
# GitHub's hosted image both have) and iPhone Duo. MUXWAY_PHONE_TYPE and MUXWAY_DUO_TYPE name others.
phone_type=${MUXWAY_PHONE_TYPE:-iPhone-18-Pro}
duo_type=${MUXWAY_DUO_TYPE:-iPhone-Duo}
# The runtime of the selected Xcode's own SDK version when it is installed (a newer one may sit
# beside it for the pose configurations below), else the newest iOS 27 one.
sdk=$(xcodebuild -version | sed -n 's/^Xcode \([0-9]*\)\.\([0-9]*\).*/\1-\2/p')
runtime=$(xcrun simctl list runtimes | sed -n "s/^iOS .* - \\(com\\.apple\\.CoreSimulator\\.SimRuntime\\.iOS-$sdk\\)\$/\\1/p" | tail -1)
[ -n "$runtime" ] || runtime=$(xcrun simctl list runtimes | sed -n 's/^iOS 27.* - \(com\.apple\.CoreSimulator\.SimRuntime\.iOS-27-[0-9]*\)$/\1/p' | tail -1)
duo_runtime=$(xcrun simctl list runtimes | sed -n 's/.* - \(com\.apple\.CoreSimulator\.SimRuntime\.iOS-27-[0-9]*-iPhone[0-9-]*\)$/\1/p' | tail -1)
[ -n "$duo_runtime" ] || duo_runtime=$runtime
phone=""; duo=""
cleanup() {
    # A simulator still being prepared (the build failed meanwhile) is let finish, then deleted.
    [ -n "${early_pid:-}" ] && wait "$early_pid" 2>/dev/null
    for d in "$phone" "$duo"; do
        [ -n "$d" ] && { xcrun simctl shutdown "$d" >/dev/null 2>&1; xcrun simctl delete "$d" >/dev/null 2>&1; }
    done
}
trap cleanup EXIT
if [ -f "$out/sims.env" ]; then
    # Made by this run id's MUXWAY_ONLY=boot call, and booting since.
    phone=$(sed -n 's/^phone=//p' "$out/sims.env"); duo=$(sed -n 's/^duo=//p' "$out/sims.env")
    rm -f "$out/sims.env"; booting=1
    note "simulators: made and booted ahead of the tests ($phone_type, $duo_type)"
elif [ -z "$runtime" ]; then
    echo "skipped: no iOS 27 simulator runtime on this Mac" > "$out/ui-skipped.txt"
else
    want iphone && phone=$(xcrun simctl create "muxway-$id-phone" "com.apple.CoreSimulator.SimDeviceType.$phone_type" "$runtime" 2>>"$out/logs/simctl.log")
    want duo && duo=$(xcrun simctl create "muxway-$id-duo" "com.apple.CoreSimulator.SimDeviceType.$duo_type" "$duo_runtime" 2>>"$out/logs/simctl.log")
    note "simulators: $phone_type ($runtime), $duo_type ($duo_runtime)"
fi

# The keyboard's introduction cards ("Speed up your typing by sliding your finger…", with a
# Continue button over the keys) marked as seen, in the simulator's own preferences: the card
# came up at the first keystroke of a test on a hosted runner and swallowed what was typed
# (run 48344759431, duo 2/2: "the typed text did not reach the pane"), later than the tests' own
# wait for it. The keys are the ones Appium sets for the same card. Nothing of the Mac changes.
quiet_keyboard() { # <device id>
    local k
    for k in DidShowContinuousPathIntroduction KeyboardDidShowProductivityTutorial DidShowGestureKeyboardIntroduction; do
        xcrun simctl spawn "$1" defaults write com.apple.keyboard.preferences "$k" -bool true >/dev/null 2>&1 || true
    done
}

# A simulator booted and settled, the boots a hosted runner needs (MUXWAY_WARM) included; the
# app is installed afterwards, in run_tests. The first simulator the run tests is prepared while
# the packages are tested and the app is built, in the background: on the hosted runner its boots
# took 10.5 of the 14 minutes before the first UI test (run 48269947534, timings.txt).
prep_sim() { # <name> <device id>
    local name=$1 device=$2
    # Booted and settled first: a simulator's first boot takes minutes (iPhone Duo's most of
    # all), and a test runner started into it gives up waiting for the accessibility service.
    xcrun simctl boot "$device" >/dev/null 2>&1
    xcrun simctl bootstatus "$device" -b >> "$out/logs/simctl-$name.log" 2>&1
    quiet_keyboard "$device"
    stamp "$name: booted"
    sleep 20
    if [ "${MUXWAY_WARM:-}" = 1 ]; then
        # A slow machine (a hosted runner): the simulator's first boot does its one-time work,
        # so it is booted a second time before a test runner asks the accessibility service.
        xcrun simctl shutdown "$device" >/dev/null 2>&1
        xcrun simctl boot "$device" >/dev/null 2>&1
        xcrun simctl bootstatus "$device" -b >> "$out/logs/simctl-$name.log" 2>&1
        sleep 30
        stamp "$name: booted again"
    fi
    touch "$out/ready-$name"
}
early=""; early_pid=""; booting=${booting:-}
if [ -n "$boot_only" ]; then
    # Booted in the background, past this script's end; the next call of the same run id takes
    # them over (and deletes them when it ends).
    for pair in "iphone:$phone" "duo:$duo"; do
        [ -n "${pair#*:}" ] && { prep_sim "${pair%%:*}" "${pair#*:}" </dev/null >/dev/null 2>&1 & disown; }
    done
    printf 'phone=%s\nduo=%s\n' "$phone" "$duo" > "$out/sims.env"
    trap - EXIT
    exit "$status"
fi
if [ -z "$booting" ] && [ "${MUXWAY_ONLY:-}" != build ] && [ "${MUXWAY_ONLY:-}" != open ]; then
    if [ -n "$phone" ]; then early=$phone; prep_sim iphone "$phone" & early_pid=$!
    elif [ -n "$duo" ]; then early=$duo; prep_sim duo "$duo" & early_pid=$!
    fi
fi

only_tests=()
if [ -n "${MUXWAY_TESTS:-}" ]; then
    IFS=, read -r -a picked <<< "$MUXWAY_TESTS"
    for t in "${picked[@]}"; do
        case "$t" in *[!A-Za-z0-9_]*|"") echo "not a test name: $t" >&2; exit 1 ;; esac
        only_tests+=("-only-testing:MuxwayUITests/FlowTests/$t")
    done
fi
if [ "${MUXWAY_LIGHT:-}" = 1 ]; then
    # The run for a Mac somebody is working on: the app's unit tests, and the UI tests named.
    only_tests+=("-only-testing:MuxwayTests")
    note "light: the app's unit tests and $(( ${#only_tests[@]} - 1 )) named UI tests"
elif [ -n "${MUXWAY_TESTS:-}" ]; then
    :
elif [ "${MUXWAY_SMOKE:-}" = 1 ]; then
    while read -r t; do
        case "$t" in ""|"#"*) continue ;; *[!A-Za-z0-9_]*) echo "not a test name in scripts/ui-smoke.txt: $t" >&2; exit 1 ;; esac
        grep -q "func $t()" App/MuxwayUITests/FlowTests.swift || { echo "scripts/ui-smoke.txt names a test FlowTests does not have: $t" >&2; exit 1; }
        only_tests+=("-only-testing:MuxwayUITests/FlowTests/$t")
    done < scripts/ui-smoke.txt
    only_tests+=("-only-testing:MuxwayTests")
    note "smoke: $(( ${#only_tests[@]} - 1 )) UI tests (scripts/ui-smoke.txt) and the app's unit tests"
elif [ -n "$shard_tag" ]; then
    while read -r t; do only_tests+=("-only-testing:MuxwayUITests/FlowTests/$t"); done < <(python3 -I scripts/ui-shards.py "${MUXWAY_SHARD%/*}" "${MUXWAY_SHARD#*/}")
    [ "${MUXWAY_SHARD%/*}" = 1 ] && only_tests+=("-only-testing:MuxwayTests")
    note "shard $MUXWAY_SHARD: $(python3 -I scripts/ui-shards.py "${MUXWAY_SHARD%/*}" "${MUXWAY_SHARD#*/}" | wc -l | tr -d ' ') UI tests (scripts/ui-shards.py)"
fi

# The repository's placeholders, on every xcodebuild command line, where they override an
# xcconfig: the owner's own identifier and team live in Config/Local.xcconfig in this clone for
# the owner's builds, and a test run must neither build with them nor write them into a log.
# The team is the placeholder, not empty, and signing is manual: with the team empty Xcode took
# the team of the account signed in to it for the simulator's entitlements (the prefix of
# `application-identifier`) and wrote it into the build log, the watch app's even with manual
# signing (found by the check below on 2026-12-07 and 08). The simulator build is signed ad hoc
# (`-`) either way, so the placeholder team needs no certificate or profile.
placeholders=(MUXWAY_BUNDLE_ID=com.example.muxway MUXWAY_APP_GROUP=group.com.example.muxway DEVELOPMENT_TEAM=ABCDE12345
              CODE_SIGN_STYLE=Manual PROVISIONING_PROFILE_SPECIFIER= CURRENT_PROJECT_VERSION=1)

derived="$PWD/build/DerivedData"
build() {
    xcodebuild build-for-testing -project Muxway.xcodeproj -scheme Muxway -configuration Debug \
        -destination "generic/platform=iOS Simulator" -derivedDataPath "$derived" \
        "${placeholders[@]}" CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- > "$out/logs/xcodebuild-build.log" 2>&1
}
# Once, a hosted Duo job's build failed before any code of ours was compiled: clang found the
# watch simulator SDK's own headers "modified since it was first processed" (run 48269947534,
# 2026-12-09), the image's SDK touched while its modules were being built. Such a build, and only
# such a build, is done once more with a fresh module cache; the summary's environment says so.
# And a build over an earlier build's products (the hosted cache of another commit, the Mac's
# clone) once failed on a name a package had gained since: "cannot find 'Glance' in scope" in the
# watch's widgets on the Mac (2026-12-10) and in the app's on a hosted runner (run 48623255868),
# the package's module built anew and its users compiled against the old one. The next build
# over the same products passed on the Mac and failed again on the hosted runner, one error
# fewer (run 48627402159). So a build that fails on such a name over products that were there
# before it is done once more without them, from nothing, and says so; code that is wrong
# fails twice.
had_products=""; [ -d "$derived/Build/Products" ] && had_products=1
if [ "${MUXWAY_PREBUILT:-}" = 1 ]; then
    # Built by another job of the run and put in place: nothing is built here.
    ls "$derived"/Build/Products/*.xctestrun >/dev/null 2>&1 || { status=1; echo "MUXWAY_PREBUILT: no .xctestrun under $derived" > "$out/logs/build-errors.txt"; }
    stamp "the app built elsewhere, in place"
elif ! build; then
    if grep -q "modified since it was first processed" "$out/logs/xcodebuild-build.log"; then
        note "build: the SDK's headers changed under the module cache; built once more with a fresh one"
        cp "$out/logs/xcodebuild-build.log" "$out/logs/xcodebuild-build-first.log"
        rm -rf "${derived:?}/ModuleCache.noindex" "${derived:?}/SDKStatCaches.noindex"
        build || { status=1; grep -E "error:|BUILD" "$out/logs/xcodebuild-build.log" | sort -u | head -60 > "$out/logs/build-errors.txt"; }
    elif [ -n "$had_products" ] && grep -q "error: cannot find .* in scope" "$out/logs/xcodebuild-build.log"; then
        note "build: a name was not found over an earlier build's products; built once more without them"
        cp "$out/logs/xcodebuild-build.log" "$out/logs/xcodebuild-build-first.log"
        rm -rf "${derived:?}/Build"; had_products=""
        build || { status=1; grep -E "error:|BUILD" "$out/logs/xcodebuild-build.log" | sort -u | head -60 > "$out/logs/build-errors.txt"; }
    else
        status=1; grep -E "error:|BUILD" "$out/logs/xcodebuild-build.log" | sort -u | head -60 > "$out/logs/build-errors.txt"
    fi
fi
stamp "app built for testing"

# The watch app and its widgets are built for the watch simulator's SDK; they run only where a
# watchOS 27 runtime is installed.
build_watch() {
    xcodebuild build -project Muxway.xcodeproj -scheme MuxwayWatch -configuration Debug \
        -destination "generic/platform=watchOS Simulator" -derivedDataPath "$derived" \
        "${placeholders[@]}" CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- > "$out/logs/xcodebuild-watch.log" 2>&1
}
if want watch && [ "${MUXWAY_PREBUILT:-}" != 1 ]; then
    if ! build_watch; then
        # Once more without an earlier build's products, as the app's build above: the app's
        # products go with them and are built again first (the tests need them).
        if [ -n "$had_products" ] && grep -q "error: cannot find .* in scope" "$out/logs/xcodebuild-watch.log"; then
            note "watch build: a name was not found over an earlier build's products; all built once more without them"
            cp "$out/logs/xcodebuild-watch.log" "$out/logs/xcodebuild-watch-first.log"
            rm -rf "${derived:?}/Build"
            build || { status=1; grep -E "error:|BUILD" "$out/logs/xcodebuild-build.log" | sort -u | head -60 > "$out/logs/build-errors.txt"; }
            build_watch || { status=1; grep -E "error:|BUILD" "$out/logs/xcodebuild-watch.log" | sort -u | head -60 > "$out/logs/watch-build-errors.txt"; }
        else
            status=1; grep -E "error:|BUILD" "$out/logs/xcodebuild-watch.log" | sort -u | head -60 > "$out/logs/watch-build-errors.txt"
        fi
    fi
    stamp "watch app built"
fi

# s18: the app's console, kept from the moment the configuration's tests began, holds no fault
# that the owner's device showed in Xcode's console on 2026-12-08: a layout feedback loop
# (SwiftUI's "onChange(of: …) action tried to update multiple times per frame") or a
# background task left open after iOS called its expiration handler (UIKit's "Background task
# still not ended after expiration handlers were called", and the warning before it, that the
# app's own task "muxway.follow" was created over 30 seconds ago). Each is counted, per kind, into
# logs/console-check-<name>.txt, and either one, or a console that was not captured, fails the
# configuration's check by name.
console_check() { # <configuration name>
    local name=$1 log="$out/logs/console-$name.log" loops=0 tasks=0 why=""
    if [ -s "$log" ]; then
        loops=$(grep -c "tried to update multiple times per frame" "$log")
        # Ours alone: UIKit's warning that the task outlived 30 s, the step before the one above.
        tasks=$(grep -cE 'Background task still not ended|"muxway\.follow"\), was created over 30 seconds ago' "$log")
        [ "$loops" -gt 0 ] && why="$loops layout loops (tried to update multiple times per frame)"
        [ "$tasks" -gt 0 ] && why="${why:+$why, }$tasks background tasks left open too long"
    else
        why="the app's console was not captured"
    fi
    {
        echo "$name: $loops tried to update multiple times per frame, $tasks background task left open too long (still not ended, or muxway.follow over 30 s)"
        [ -s "$log" ] && grep -o "onChange(of: [^)]*) action tried to update multiple times per frame" "$log" | sort | uniq -c | sed 's/^ */  /'
    } > "$out/logs/console-check-$name.txt"
    [ -n "$why" ] && status=1
    {
        echo '<?xml version="1.0" encoding="UTF-8"?>'
        echo "<testsuite name=\"console-$name$shard_tag\" tests=\"1\" failures=\"$([ -n "$why" ] && echo 1 || echo 0)\">"
        echo "  <testcase classname=\"mac.RunChecks\" name=\"s18_noLayoutLoopOrOpenBackgroundTaskInTheConsole_$name$shard_tag\" time=\"0\">"
        [ -n "$why" ] && echo "    <failure message=\"$name: $why; see logs/console-check-$name.txt\"/>"
        echo '  </testcase>'
        echo '</testsuite>'
    } > "$out/xunit/console-$name$shard_tag.xml"
}

# What XCUITest itself spent and redid in a configuration, one line each in xcuitest.txt, which the
# summary shows: the waits for the app to idle that ran out (60 s each: "App animations complete
# notification not received", issue #6) and the steps the tests did again after the runner gave
# up on launching, bringing back or ending an app (issue #5; the tests write retry-*.txt), and
# the presses made once more because the first did not take the keyboard (refocus-*.txt).
runner_check() { # <configuration name>
    local name=$1 waits retries presses
    waits=$(grep -c "App animations complete notification not received" "$out/logs/xcodebuild-test-$name.log" 2>/dev/null)
    retries=$(find "$out/screens/$name" -name 'retry-*.txt' 2>/dev/null | wc -l | tr -d ' ')
    presses=$(find "$out/screens/$name" -name 'refocus-*.txt' 2>/dev/null | wc -l | tr -d ' ')
    echo "$name$shard_tag: ${waits:-0} waits for the app to idle ran out (60 s each), $retries steps done again after XCUITest gave up, $presses presses made again for the keyboard" >> "$out/xcuitest.txt"
}

run_tests() { # <name> <device id> <extra xcodebuild arguments...>
    local name=$1 device=$2; shift 2
    [ -n "$device" ] || return 0
    local result="$out/$name.xcresult"
    if [ -n "$booting" ]; then
        # Booting since the boot call; 30 minutes at most.
        local waited=0
        until [ -f "$out/ready-$name" ] || [ "$waited" -ge 1800 ]; do sleep 5; waited=$((waited + 5)); done
    elif [ "$device" = "$early" ] && [ -n "$early_pid" ]; then wait "$early_pid"; early_pid=""
    else prep_sim "$name" "$device"; fi
    cat "$out/logs/simctl-$name.log" >> "$out/logs/simctl.log" 2>/dev/null; rm -f "$out/logs/simctl-$name.log"
    if [ "${MUXWAY_WARM:-}" = 1 ]; then
        # And the app is launched once before a test runner asks the accessibility service about it.
        warm="$derived/Build/Products/Debug-iphonesimulator/Muxway.app"
        xcrun simctl install "$device" "$warm" >> "$out/logs/simctl.log" 2>&1
        xcrun simctl launch "$device" "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$warm/Info.plist")" -fixture demo >> "$out/logs/simctl.log" 2>&1
        sleep 45
        xcrun simctl terminate "$device" "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$warm/Info.plist")" >/dev/null 2>&1
        stamp "$name: the app launched once"
    fi
    local began; began=$(date "+%Y-%m-%d %H:%M:%S")
    TEST_RUNNER_MUXWAY_SHOTS="$out/screens/$name" TEST_RUNNER_MUXWAY_HUB="$hub" TEST_RUNNER_MUXWAY_TOKEN="$token" TEST_RUNNER_MUXWAY_CONFIG="$name" \
    xcodebuild test-without-building -project Muxway.xcodeproj -scheme Muxway -configuration Debug \
        -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$derived" -resultBundlePath "$result" \
        -parallel-testing-enabled NO "${placeholders[@]}" "$@" ${only_tests[@]+"${only_tests[@]}"} > "$out/logs/xcodebuild-test-$name.log" 2>&1 || status=1
    stamp "$name: tests"
    # The result as JUnit XML, for the run's one results.xml.
    xcrun xcresulttool get test-results tests --path "$result" > "$out/logs/$name-tests.json" 2>/dev/null \
        && python3 scripts/xcresult-junit.py "$name" "$out/logs/$name-tests.json" "$out/xunit/$name$shard_tag.xml" || status=1
    xcrun simctl spawn "$device" log show --start "$began" --predicate 'process == "Muxway"' --style compact > "$out/logs/console-$name.log" 2>/dev/null
    console_check "$name"
    runner_check "$name"
    # MUXWAY_SYSLOG=1 (the hosted runner sets it): what the simulator's own system said about
    # the app while the tests ran, for a launch or a terminate that failed outside the app's
    # log: what the processes that start and end an app said about it or about ending one.
    # Bounded (the last 60000 lines), with any account's home path replaced as it is written.
    # Never with a hub in reach: the system logs an app's launch arguments, and the run's token
    # is one of them (the run's own secret check found it there, on 2026-12-07). So it is the
    # hosted runner's log only; a round on the owner's Mac has a hub and keeps none.
    if [ "${MUXWAY_SYSLOG:-}" = 1 ] && [ -z "$token" ]; then
        xcrun simctl spawn "$device" log show --start "$began" --style compact --info \
            --predicate 'process IN {"SpringBoard", "runningboardd", "testmanagerd", "backboardd", "launchd_sim", "assertiond"} AND (eventMessage CONTAINS[c] "muxway" OR eventMessage CONTAINS[c] "terminat" OR eventMessage CONTAINS[c] "jetsam" OR eventMessage CONTAINS[c] "watchdog")' \
            2>/dev/null | sed -E 's#/Users/[A-Za-z0-9._-]+#~#g' | tail -n 60000 > "$out/logs/system-$name.log"
    fi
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

# iPhone Duo OPEN (the app's main configuration) and PART-FOLDED, only when asked for with
# MUXWAY_DUO_POSES=open,half: the routine run is the folded Duo. A test sets the pose itself
# with XCUIDevice.hinge, which needs the Xcode 27.3 SDK and an iOS 27.3 simulator runtime: the
# 27.2 runtime answers "Getting hinge angle is unsupported on this device". MUXWAY_XCODE_BETA
# names that Xcode; it is used through DEVELOPER_DIR for these commands alone and the machine's
# selected Xcode is not touched. Where it or the runtime is missing (the hosted runner too) the
# configurations are skipped and the summary says why. With MUXWAY_COMPARE=1 the same build
# also runs the iPhone and the folded Duo suites on the 27.3 runtime, to tell the two SDKs apart.
beta=${MUXWAY_XCODE_BETA:-}
beta_devs=""
beta_cleanup() { for d in $beta_devs; do xcrun simctl shutdown "$d" >/dev/null 2>&1; xcrun simctl delete "$d" >/dev/null 2>&1; done; }
skip_poses() { note "duo-open and duo-half skipped: $1"; echo "duo-open and duo-half skipped: $1" > "$out/duo-open-skipped.txt"; }
poses=${MUXWAY_DUO_POSES:-}
if [ "${MUXWAY_ONLY:-}" = build ] || [ "${MUXWAY_ONLY:-}" = hub ] || [ -s "$out/logs/build-errors.txt" ]; then
    :
elif [ -z "$poses" ]; then
    # Asked for by name: a round from scripts/e2e.sh asks for both whenever the Mac is in reach;
    # the hosted runner, which has neither the Xcode nor the runtime they need, does not.
    skip_poses "not asked for here (MUXWAY_DUO_POSES=open,half asks; a round on the owner's Mac runs them whenever the Mac is in reach)"
elif [ -z "$beta" ] || [ ! -d "$beta/Contents/Developer" ]; then
    skip_poses "no Xcode with the hinge API here (MUXWAY_XCODE_BETA names one; the API is new in Xcode 27.3)"
else
    beta_dev="$beta/Contents/Developer"
    runtime3=$(DEVELOPER_DIR="$beta_dev" xcrun simctl list runtimes | sed -n 's/^iOS 27\.[3-9].* - \(com\.apple\.CoreSimulator\.SimRuntime\.iOS-27-[0-9]*\)$/\1/p' | tail -1)
    if [ -z "$runtime3" ]; then
        skip_poses "no iOS 27.3 simulator runtime on this Mac"
    else
        derived3="$PWD/build/DerivedDataBeta"
        note "poses: $(DEVELOPER_DIR="$beta_dev" xcodebuild -version | tr '\n' ' '), runtime $runtime3"
        if ! DEVELOPER_DIR="$beta_dev" xcodebuild build-for-testing -project Muxway.xcodeproj -scheme Muxway -configuration Debug \
            -destination "generic/platform=iOS Simulator" -derivedDataPath "$derived3" \
            "${placeholders[@]}" CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- > "$out/logs/xcodebuild-build-beta.log" 2>&1; then
            status=1
            grep -E "error:|BUILD" "$out/logs/xcodebuild-build-beta.log" | sort -u | head -40 > "$out/logs/build-errors-beta.txt"
            skip_poses "the build with the other Xcode failed (logs/build-errors-beta.txt)"
        else
            run_beta() { # <name> <device type> <extra arguments...>
                local name=$1 type=$2; shift 2
                local device began result="$out/$name.xcresult"
                device=$(DEVELOPER_DIR="$beta_dev" xcrun simctl create "muxway-$id-$name" "com.apple.CoreSimulator.SimDeviceType.$type" "$runtime3" 2>>"$out/logs/simctl.log") || { status=1; return; }
                beta_devs="$beta_devs $device"
                xcrun simctl boot "$device" >/dev/null 2>&1
                xcrun simctl bootstatus "$device" -b >> "$out/logs/simctl.log" 2>&1
                DEVELOPER_DIR="$beta_dev" quiet_keyboard "$device"
                sleep 20
                began=$(date "+%Y-%m-%d %H:%M:%S")
                DEVELOPER_DIR="$beta_dev" TEST_RUNNER_MUXWAY_SHOTS="$out/screens/$name" TEST_RUNNER_MUXWAY_CONFIG="$name" \
                TEST_RUNNER_MUXWAY_HUB="$hub" TEST_RUNNER_MUXWAY_TOKEN="$token" \
                xcodebuild test-without-building -project Muxway.xcodeproj -scheme Muxway -configuration Debug \
                    -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$derived3" -resultBundlePath "$result" \
                    -parallel-testing-enabled NO "${placeholders[@]}" "$@" ${only_tests[@]+"${only_tests[@]}"} > "$out/logs/xcodebuild-test-$name.log" 2>&1 || status=1
                stamp "$name: tests"
                DEVELOPER_DIR="$beta_dev" xcrun xcresulttool get test-results tests --path "$result" > "$out/logs/$name-tests.json" 2>/dev/null \
                    && python3 scripts/xcresult-junit.py "$name" "$out/logs/$name-tests.json" "$out/xunit/$name.xml" || status=1
                DEVELOPER_DIR="$beta_dev" xcrun simctl spawn "$device" log show --start "$began" --predicate 'process == "Muxway"' --style compact > "$out/logs/console-$name.log" 2>/dev/null
                console_check "$name"
                runner_check "$name"
                # What the displays say when the configuration's tests are over, from outside the tests.
                { xcrun devicectl device info displays --device "$device" 2>/dev/null || true; } | grep -E "[0-9]: LCD" > "$out/logs/$name-displays.txt"
                xcrun simctl shutdown "$device" >/dev/null 2>&1
                xcrun simctl delete "$device" >/dev/null 2>&1
                rm -rf "${result:?}"
                note "$name: $type on $runtime3, built with the Xcode at MUXWAY_XCODE_BETA"
            }
            case ",$poses," in *,open,*) run_beta duo-open "$duo_type" -skip-testing:MuxwayTests ;; esac
            case ",$poses," in *,half,*) run_beta duo-half "$duo_type" -skip-testing:MuxwayTests ;; esac
            if [ "${MUXWAY_ONLY:-}" != open ] && [ "${MUXWAY_COMPARE:-}" = 1 ]; then
                run_beta iphone-27-3 "$phone_type"
                run_beta duo-27-3 "$duo_type" -skip-testing:MuxwayTests
            fi
            beta_cleanup
        fi
    fi
fi

# Nothing of Config/Local.xcconfig in the run: its identifier, team, group and profile are
# searched for in every file, the files they are found in are named (never the values), the
# run fails, and the values are replaced before anything is copied back.
if [ -f Config/Local.xcconfig ]; then
    found=""; searched=0
    while IFS= read -r value; do
        [ ${#value} -ge 6 ] || continue
        case "$value" in com.example.muxway|group.com.example.muxway) continue ;; esac
        searched=$((searched + 1))
        in_files=$(grep -rlF -- "$value" "$out" 2>/dev/null | sed "s#^$out/##" | tr '\n' ' ')
        [ -n "$in_files" ] || continue
        found="$found$in_files"
        pattern=$(printf '%s' "$value" | sed 's/[][\\.*^$#]/\\&/g')
        grep -rlF -- "$value" "$out" 2>/dev/null | while read -r f; do sed -i '' -e "s#$pattern#<local>#g" "$f" 2>/dev/null; done
    done < <(sed -En 's/^[[:space:]]*(MUXWAY_BUNDLE_ID|MUXWAY_APP_GROUP|DEVELOPMENT_TEAM|PROVISIONING_PROFILE_SPECIFIER)[[:space:]]*=[[:space:]]*//p' Config/Local.xcconfig | sed -E 's/[[:space:]]*(\/\/.*)?$//')
    if [ -n "$found" ]; then
        echo "FOUND a value of Config/Local.xcconfig in: $found" > "$out/local-config-check.txt"
        status=1
    else
        echo "$searched values of Config/Local.xcconfig searched: none found" > "$out/local-config-check.txt"
    fi
    # The check is a result of the run like any test: a finding fails it by name.
    {
        echo '<?xml version="1.0" encoding="UTF-8"?>'
        echo "<testsuite name=\"local-config\" tests=\"1\" failures=\"$([ -n "$found" ] && echo 1 || echo 0)\">"
        echo '  <testcase classname="mac.RunChecks" name="s17_nothingOfLocalXcconfigInTheRun" time="0">'
        [ -n "$found" ] && echo '    <failure message="a value of Config/Local.xcconfig was in the run; see local-config-check.txt"/>'
        echo '  </testcase>'
        echo '</testsuite>'
    } > "$out/xunit/local-config.xml"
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
