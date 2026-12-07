#!/usr/bin/env bash
# Runs ON THE MAC, in the clone, after a build (scripts/mac-tests.sh leaves one in
# build/DerivedData). Takes a screenshot of every main screen on an iPhone and on a folded
# iPhone Duo simulator this script creates and deletes, from the app's fixture hub: synthetic
# content only, no network. The pane list and the pane view in all three themes, the rest in
# amber. Output: test-runs/<id>/shots/<device>-<screen>-<theme>.png
#   scripts/mac-shots.sh <id>
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
id=${1:?run id}
case "$id" in *[!A-Za-z0-9-]*|"") echo "not a run id: $id" >&2; exit 1 ;; esac
out="$PWD/test-runs/$id/shots"
mkdir -p "$out"
app="$PWD/build/DerivedData/Build/Products/Debug-iphonesimulator/Muxway.app"
[ -d "$app" ] || { echo "no build at $app: run scripts/mac-tests.sh first" >&2; exit 1; }
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")

# The simulators' device types: an ordinary iPhone (iPhone 18 Pro, which the owner's Mac and
# GitHub's hosted image both have) and iPhone Duo. MUXWAY_PHONE_TYPE and MUXWAY_DUO_TYPE name others.
phone_type=${MUXWAY_PHONE_TYPE:-iPhone-18-Pro}
duo_type=${MUXWAY_DUO_TYPE:-iPhone-Duo}
runtime=$(xcrun simctl list runtimes | sed -n 's/^iOS 27.* - \(com\.apple\.CoreSimulator\.SimRuntime\.iOS-27-[0-9]*\)$/\1/p' | tail -1)
duo_runtime=$(xcrun simctl list runtimes | sed -n 's/.* - \(com\.apple\.CoreSimulator\.SimRuntime\.iOS-27-[0-9]*-iPhone[0-9-]*\)$/\1/p' | tail -1)
[ -n "$duo_runtime" ] || duo_runtime=$runtime
[ -n "$runtime" ] || { echo "no iOS 27 simulator runtime on this Mac" >&2; exit 1; }
phone=$(xcrun simctl create "muxway-$id-shots-phone" "com.apple.CoreSimulator.SimDeviceType.$phone_type" "$runtime")
duo=$(xcrun simctl create "muxway-$id-shots-duo" "com.apple.CoreSimulator.SimDeviceType.$duo_type" "$duo_runtime")
cleanup() {
    for d in "$phone" "$duo"; do
        xcrun simctl shutdown "$d" >/dev/null 2>&1
        xcrun simctl delete "$d" >/dev/null 2>&1
    done
}
trap cleanup EXIT

shoot() { # <device name> <device id> <display argument or ""> <screen> <theme>
    local name=$1 dev=$2 display=$3 screen=$4 theme=$5
    xcrun simctl terminate "$dev" "$bundle" >/dev/null 2>&1
    [ "$theme" = paper ] && xcrun simctl ui "$dev" appearance light || xcrun simctl ui "$dev" appearance dark
    xcrun simctl launch "$dev" "$bundle" -fixture demo -screen "$screen" -theme "$theme" >/dev/null
    sleep 4
    # shellcheck disable=SC2086
    xcrun simctl io "$dev" screenshot $display "$out/$name-$screen-$theme.png" >/dev/null 2>&1 || echo "no screenshot: $name $screen $theme"
}

for pair in "phone:$phone:" "duo-folded:$duo:--display=1"; do
    name=${pair%%:*}; rest=${pair#*:}; dev=${rest%%:*}; display=${rest#*:}
    xcrun simctl boot "$dev" >/dev/null 2>&1
    xcrun simctl bootstatus "$dev" -b >/dev/null 2>&1
    xcrun simctl install "$dev" "$app"
    for theme in amber green paper; do
        shoot "$name" "$dev" "$display" list "$theme"
        shoot "$name" "$dev" "$display" pane "$theme"
    done
    for screen in tiles inbox mail settings; do shoot "$name" "$dev" "$display" "$screen" amber; done
    if [ "$name" = duo-folded ]; then
        # A STAND-IN, not the open pose: no command opens the simulator's hinge, so the app is
        # put into a resizable scene of the inner display's size instead. It shows the
        # regular-width layout (the list beside the pane); it has no fold, no camera region and
        # not the system's own bar placement. The files say so in their names.
        for spec in landscape:951x669:list landscape:951x669:pane landscape:951x669:tiles portrait:669x951:tiles; do
            pose=${spec%%:*}; rest=${spec#*:}; size=${rest%%:*}; screen=${rest#*:}
            xcrun simctl terminate "$dev" "$bundle" >/dev/null 2>&1
            xcrun simctl launch "$dev" "$bundle" -fixture demo -screen "$screen" -theme amber >/dev/null
            sleep 3
            (xcrun devicectl device appResize start --device "$dev" --preferred-size "$size" >/dev/null 2>&1 &)
            sleep 7
            xcrun simctl io "$dev" screenshot --display=5 "$out/duo-innersize-standin-$pose-$screen-amber.png" >/dev/null 2>&1 \
                || echo "no screenshot: stand-in $pose $screen"
            pkill -f "appResize start --device $dev" 2>/dev/null
            sleep 1
        done
    fi
    xcrun simctl shutdown "$dev" >/dev/null 2>&1
done

# iPhone Duo OPEN, on the kept simulator someone opened by hand (see scripts/mac-tests.sh): the
# inner display, in both orientations. Never shut down here. Skipped, and said so, when that
# simulator is not booted with its inner display active.
open_id=$(xcrun simctl list devices | grep "muxway-duo-open" | grep "(Booted)" | grep -oE "[0-9A-F-]{36}" | head -1)
open_active() {
    local said
    said=$(xcrun devicectl device info displays --device "$1" 2>/dev/null || true)
    case "$said" in *"LCD-1 (active)"*) return 0 ;; *) return 1 ;; esac
}
if [ -n "$open_id" ] && open_active "$open_id"; then
    xcrun simctl install "$open_id" "$app"
    for pose in landscape portrait; do
        [ "$pose" = landscape ] && o=landscapeRight || o=portrait
        xcrun devicectl device orientation set --device "$open_id" "$o" -q >/dev/null 2>&1
        sleep 2
        for spec in list:amber pane:amber pane:green pane:paper tiles:amber inbox:amber mail:amber settings:amber; do
            screen=${spec%%:*}; theme=${spec#*:}
            xcrun simctl terminate "$open_id" "$bundle" >/dev/null 2>&1
            [ "$theme" = paper ] && xcrun simctl ui "$open_id" appearance light || xcrun simctl ui "$open_id" appearance dark
            xcrun simctl launch "$open_id" "$bundle" -fixture demo -screen "$screen" -theme "$theme" >/dev/null
            sleep 4
            xcrun simctl io "$open_id" screenshot --display=3 "$out/duo-open-$pose-$screen-$theme.png" >/dev/null 2>&1 || echo "no screenshot: duo-open $pose $screen"
        done
    done
    xcrun simctl terminate "$open_id" "$bundle" >/dev/null 2>&1
    xcrun simctl ui "$open_id" appearance dark
    open_active "$open_id" \
        || echo "duo-open INVALID: the inner display was no longer active after the screenshots" > "$out/duo-open-invalid.txt"
else
    echo "duo-open skipped: the kept simulator is not booted and open" > "$out/duo-open-skipped.txt"
fi

# The watch app, where a watchOS 27 runtime is installed (MUXWAY_WATCH_TYPE names the watch;
# Apple Watch Series 11, 46 mm, unless said otherwise): the board, a pane and the reply menu
# from its own fixture (no phone, no link).
watch_app="$PWD/build/DerivedData/Build/Products/Debug-watchsimulator/MuxwayWatch.app"
watch_runtime=$(xcrun simctl list runtimes | sed -n 's/^watchOS 27.* - \(com\.apple\.CoreSimulator\.SimRuntime\.watchOS-27-[0-9]*\)$/\1/p' | tail -1)
if [ -d "$watch_app" ] && [ -n "$watch_runtime" ]; then
    watch_bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$watch_app/Info.plist")
    watch=$(xcrun simctl create "muxway-$id-shots-watch" "com.apple.CoreSimulator.SimDeviceType.${MUXWAY_WATCH_TYPE:-Apple-Watch-Series-11-46mm}" "$watch_runtime")
    xcrun simctl boot "$watch" >/dev/null 2>&1
    xcrun simctl bootstatus "$watch" -b >/dev/null 2>&1
    xcrun simctl install "$watch" "$watch_app"
    for screen in board pane reply; do
        xcrun simctl terminate "$watch" "$watch_bundle" >/dev/null 2>&1
        xcrun simctl launch "$watch" "$watch_bundle" -fixture demo -screen "$screen" >/dev/null
        sleep 5
        xcrun simctl io "$watch" screenshot "$out/watch-$screen.png" >/dev/null 2>&1 || echo "no screenshot: watch $screen"
    done
    xcrun simctl shutdown "$watch" >/dev/null 2>&1
    xcrun simctl delete "$watch" >/dev/null 2>&1
else
    echo "the watch app was not run: no build of it, or no watchOS 27 runtime on this Mac" > "$out/watch-skipped.txt"
fi
ls "$out" | wc -l | tr -d ' '
