#!/usr/bin/env bash
# Put a map on the home screen of a running Android Automotive build. Runs on the host.
#
#   scripts/car-map.sh ADDRESS [APK]
#
#   ADDRESS  where adb reaches Android: localhost for the VM, or the notebook's address as
#            Settings -> About shows it (port 5555 is assumed)
#   APK      the Organic Maps package (default: the newest OrganicMaps-*.apk in
#            ~/aosp/apps/organicmaps). It is the "...-web-release.apk" from
#            https://github.com/organicmaps/organicmaps/releases
#
# An image with Google Maps built in (README.md, "Google Maps") has its map already, and so
# has one where Google Maps was installed by hand. There this script only looks after the
# card: it restarts Google Maps and the launcher when the app's window has left the card,
# and names the command that hands the card to Organic Maps instead.
#
# AOSP has no maps app, so the map card of the car launcher shows a placeholder. This
# installs Organic Maps (offline maps from OpenStreetMap) and makes the card show it:
#
#   1. installs the app, or updates it, keeping its downloaded maps
#   2. switches on CarLauncherMapOverlayLocal, the launcher setting that names the app
#      (device/shared/products/rro). If the image was built without it, or with an older
#      one, the overlay is installed from the build output first.
#   3. disables AOSP's maps placeholder for the user of the screen: the launcher uses that
#      setting only when Android knows no maps app
#   4. checks where the app keeps its maps, and says what to change in the app when that
#      is shared storage (the reason, which only older images have, is at that step below)
#   5. if the image was built before the multi-window fix (see README.md), sets
#      enable_freeform_support, which takes effect at the next restart of Android
#   6. checks that the app's window is still inside the card, and restarts the app and the
#      launcher if it is not, or if one of the steps above changed something; a window
#      that is in the card but hidden behind the home screen is moved to the front. Run
#      again with everything in place, it changes and restarts nothing and only reports.
#
# The map then lives in the card and nowhere else. Its icon in the dock (bottom row) shows
# the home screen. On an image built before 20:42 UTC on 2026-11-16 two things leave the
# card white, and step 6 repairs both (README.md): a tap on the app's icon in the list of
# all apps (the app's window leaves the card and stays behind the home screen), and Home
# pressed while the home screen shows (the window is hidden behind the home screen).
#
# It has to be run again after the card was rewritten or the VM recreated: all of this is
# in Android's data, which that erases. The first start of the app asks to download its
# world map (70 MB).
#
# To undo:  adb shell pm enable --user 10 com.android.car.mapsplaceholder
#           adb shell am force-stop --user 10 com.android.car.carlauncher
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$here/scripts/env.sh"

app=app.organicmaps.web                         # the package the overlay names
overlay=com.android.car.carlauncher.rro.localmap
placeholder=com.android.car.mapsplaceholder
launcher=com.android.car.carlauncher

[[ $# -ge 1 && $# -le 2 && "$1" != -* ]] || { sed -n '2,10p' "${BASH_SOURCE[0]}"; exit 1; }
serial="$1"
[[ "$serial" == *:* ]] || serial+=":5555"

# Output of a command on the device. Always taken into a variable first and searched
# afterwards: with pipefail, "adb ... | grep -q" fails when grep stops reading early.
on_device() { adb -s "$serial" shell "$@" </dev/null | tr -d '\r'; }

# "adb connect" reports success for a connection that is still listed from an earlier boot
# of the device and is dead, and it exits with 0 when it fails; so start from nothing and
# judge by the device's state.
adb disconnect "$serial" >/dev/null 2>&1 || true
state=""
for _ in 1 2 3 4 5; do
    timeout 20 adb connect "$serial" >/dev/null 2>&1 || true
    state="$(timeout 10 adb -s "$serial" get-state 2>/dev/null || true)"
    [[ "$state" == device ]] && break
    adb disconnect "$serial" >/dev/null 2>&1 || true
    sleep 2
done
[[ "$state" == device ]] || die "adb cannot reach $serial (is Android running and on this network? the address is in Settings -> About)"
booted="$(on_device getprop sys.boot_completed 2>/dev/null || true)"
[[ "$booted" == 1 ]] || die "Android at $serial has not finished starting; try again in a minute"
features="$(on_device pm list features)"
[[ "$features" == *android.hardware.type.automotive* ]] \
    || die "$(on_device getprop ro.product.name) is not an Android Automotive build"
user="$(on_device am get-current-user)"

# The launcher asks Android for a maps app and uses this script's setting only when the
# answer is AOSP's placeholder or there is none. On an image with Google Maps built in
# (device/shared/apps/google) the answer is Google Maps: Organic Maps would be installed
# and never shown.
answer="$(on_device cmd package resolve-activity --brief --user "$user" -a android.intent.action.MAIN \
    -c android.intent.category.APP_MAPS -c android.intent.category.DEFAULT 2>/dev/null | tail -n 1 || true)"

# Where the window of a package is: the mode of the task that holds its activity, as
# "dumpsys activity containers" prints it, or nothing when it has no window. In the card it
# is a task in "multi-window" mode with the card's bounds. A tap on the app's icon in the
# list of all apps makes it a full-screen task (the launch takes over the mode of the
# full-screen list, TaskLaunchParamsModifier: "inherit-from-source=fullscreen"), the
# launcher at once comes in front of it, and the card is left white. Nothing on the screen
# undoes that; stopping the app and the launcher does.
window_mode() {
    local line mode=""
    while IFS= read -r line; do
        if [[ "$line" =~ Task=[0-9]+\ .*\ mode=([A-Za-z-]+) ]]; then
            mode="${BASH_REMATCH[1]}"
        elif [[ "$line" == *"ActivityRecord{"*" $1/"* ]]; then
            echo "$mode"
            return 0
        fi
    done <<<"$(on_device dumpsys activity containers)"
}

# Whether the map is hidden behind the home screen: its task is still the card's, but the
# launcher's task lies above it. Home pressed while the home screen shows does that on an
# image built before the evening of 2026-11-16 (the launcher asks for the map to come back
# and the request is dropped; see README.md). Starting the app the way its icon does moves
# its task to the top again, without stopping anything.
behind_home() {
    local top
    top="$(on_device dumpsys activity containers \
        | sed -n 's/.*ActivityRecord{[0-9a-f]* u[0-9]* \([^ ]*\) t[0-9]*}.*/\1/p' | head -n 1)"
    [[ "$top" == "$launcher/"*CarLauncher ]]
}
bring_to_front() {
    on_device am start --user "$user" -a android.intent.action.MAIN \
        -c android.intent.category.LAUNCHER -p "$1" >/dev/null 2>&1 || true
}

if [[ "$answer" == */* && "$answer" != "$placeholder"/* && "$answer" != "$app"/* ]]; then
    other="${answer%%/*}"
    echo "map card:     belongs to $other, the maps app that Android knows"
    window="$(window_mode "$other")"
    if [[ -z "$window" ]]; then
        # Red card: the app died (on an image without the storage patch it does at every
        # start-up). The launcher starts it again when it starts itself.
        echo "card:         the app was not running"
        on_device am force-stop --user "$user" "$launcher"
        echo "Done: the launcher was restarted, and the card starts the app again."
    elif [[ "${window,,}" == multi-window ]] && behind_home; then
        echo "card:         the app's window was behind the home screen (Home was pressed there)"
        bring_to_front "$other"
        echo "Done: the app's window was moved to the front, and the card shows it again."
    elif [[ "${window,,}" == multi-window ]]; then
        echo "card:         shows the app; nothing was changed"
    else
        echo "card:         the app's window had left the card (its icon was tapped in the list of all apps)"
        on_device am force-stop --user "$user" "$other"
        on_device am force-stop --user "$user" "$launcher"
        echo "Done: the app and the launcher were restarted, and the card shows the app again."
    fi
    echo "On an image built before 20:42 UTC on 2026-11-16: use the map in the card or its icon in the dock, not its icon in the list of all apps."
    echo "Organic Maps is not set up while that app is there. To give it the card:"
    echo "  adb -s $serial shell pm disable-user --user $user $other      (back: pm enable --user $user $other)"
    echo "and run this script again."
    exit 0
fi

shopt -s nullglob
apk="${2:-}"
if [[ -z "$apk" ]]; then
    found=("$AOSP_WORK"/apps/organicmaps/OrganicMaps-*.apk)     # sorted, so the last is the newest
    [[ ${#found[@]} -gt 0 ]] || die "no Organic Maps APK: give its path, or put one in $AOSP_WORK/apps/organicmaps"
    apk="${found[-1]}"
fi
[[ -f "$apk" ]] || die "no such file: $apk"

# Set to 1 by every step that changes something. Only then are the app and the launcher
# restarted at the end, so that running this again just to see the state is harmless (it
# does not interrupt a download in the app, for one).
changed=0

# The app. Installed only when it is missing or of another version than the file (65 MB
# over Wi-Fi otherwise, every time). The file's version comes from aapt2 of the build
# output; without it the app is simply installed.
apk_version=""
aapt2="$AOSP_OUT/host/linux-x86/bin/aapt2"
if [[ -x "$aapt2" ]]; then
    badge="$("$aapt2" dump badging "$apk" 2>/dev/null || true)"
    [[ "$badge" =~ versionCode=\'([0-9]+)\' ]] && apk_version="${BASH_REMATCH[1]}"
fi
dev_version=""
packages="$(on_device pm list packages --user "$user")"
if grep -qx "package:$app" <<<"$packages"; then
    info="$(on_device dumpsys package "$app" 2>/dev/null || true)"
    [[ "$info" =~ versionCode=([0-9]+) ]] && dev_version="${BASH_REMATCH[1]}"
fi
if [[ -n "$apk_version" && "$apk_version" == "$dev_version" ]]; then
    echo "app:          already installed ($(basename "$apk"))"
else
    echo "app:          installing $(basename "$apk")"
    adb -s "$serial" install -r "$apk" >/dev/null
    changed=1
    packages="$(on_device pm list packages --user "$user")"
    grep -qx "package:$app" <<<"$packages" \
        || die "this APK is not $app, the package that the launcher setting names"
fi

# The overlay. It is judged by the value the launcher gets, so that an image built with an
# older overlay, or with none, gets the current one from the build output.
setting="$launcher:array/config_homeCardPreferredMapActivities"
want="category=android.intent.category.LAUNCHER;component=$app/"
overlay_in_effect() {
    value="$(on_device cmd overlay lookup --user "$user" "$launcher" "$setting" 2>/dev/null || true)"
    [[ "$value" == *"$want"* ]]
}
overlay_on() {
    on_device cmd overlay enable --user "$user" "$overlay" >/dev/null 2>&1 || true
    overlay_in_effect
}
overlay_in_effect || changed=1
if ! overlay_on; then
    newest=""
    for f in "$AOSP_OUT"/target/product/*/product/overlay/CarLauncherMapOverlayLocal.apk; do
        [[ -z "$newest" || "$f" -nt "$newest" ]] && newest="$f"
    done
    [[ -n "$newest" ]] || die "this image has no current CarLauncherMapOverlayLocal and the build output has none either; build a car product first"
    echo "overlay:      installing $newest"
    adb -s "$serial" install -r "$newest" >/dev/null
    # The overlay manager learns of a new package a moment after the install returns, and
    # "overlay enable" before that fails with "Unable to retrieve overlay information".
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        overlay_on && break
        sleep 1
    done
fi
overlay_on || die "the overlay $overlay is not in effect (see: adb -s $serial shell cmd overlay dump $overlay)"
echo "overlay:      on for user $user"

if ! grep -qx "package:$placeholder" <<<"$packages"; then
    # An image with Google Maps built in has no placeholder (see above for how this
    # script gets here on such an image: Google Maps was disabled).
    echo "placeholder:  not in this image"
else
    disabled="$(on_device pm list packages -d --user "$user")"
    if ! grep -qx "package:$placeholder" <<<"$disabled"; then
        on_device pm disable-user --user "$user" "$placeholder" >/dev/null
        changed=1
    fi
    echo "placeholder:  disabled for user $user"
fi

# Where the app keeps its maps. By default that is shared storage (/storage/emulated/N),
# and an image built before 2026-11-16 (without patches/frameworks/base/0001-...) unmounts
# shared storage once, about ten seconds after every start-up, killing whatever has files
# open there (README.md, known problems). The card starts the app at boot, so the app is
# killed at every boot of such an image and the card left red. The app's own folder is not
# affected, and the app can move its maps there, but only the app: it chooses shared
# storage at its first start whatever its settings file says (writing StoragePath there
# beforehand was tried on 2026-11-15 and overwritten). So this only reads the setting (as
# root, which a userdebug build has) and says what to do. Whether the running image has
# the patch cannot be read from it; its log shows it: "Scheduling reset in 10s" right after
# start-up without the patch, no such line with it.
data="/data/user/$user/$app"
storage="$(on_device su 0 sed -n 's/^StoragePath=//p' "$data/files/settings.ini" 2>/dev/null || true)"
manual=0
if [[ "$storage" == "$data"/* ]]; then
    echo "maps:         kept in the app's own folder"
else
    manual=1
    echo "maps:         kept on shared storage (the app's default)"
fi

# The card is a window embedded in the launcher, which needs multi-window. Android has it
# when one of these features is declared, or with the developer setting below.
restart=0
if [[ "$features" != *activities_on_secondary_displays* && "$features" != *freeform_window_management* \
        && "$features" != *picture_in_picture* ]]; then
    if [[ "$(on_device settings get global enable_freeform_support)" != 1 ]]; then
        on_device settings put global enable_freeform_support 1
        restart=1
    fi
    echo "image:        built before the multi-window fix; enable_freeform_support is set in its place"
fi

# Where the app's window is (window_mode above). Not judged when Android still has to be
# restarted for multi-window (the window is full-screen then for that reason).
window="$(window_mode "$app")"
if [[ $changed -eq 1 || $restart -eq 1 ]]; then
    :
elif [[ -z "$window" ]]; then
    echo "card:         the app is not running (opening any other app and coming back starts it)"
elif [[ "${window,,}" == multi-window ]] && behind_home; then
    echo "card:         the app's window was behind the home screen (Home was pressed there); moved to the front"
    bring_to_front "$app"
elif [[ "${window,,}" == multi-window ]]; then
    echo "card:         shows the app"
else
    echo "card:         the app's window had left the card (its icon was tapped in the list of all apps)"
    changed=1
fi

# After a change both are stopped, so that the launcher starts the app anew inside its
# card. No Home key here: Home pressed on the home screen blanks the card (see README.md).
if [[ $changed -eq 1 || $restart -eq 1 ]]; then
    on_device am force-stop --user "$user" "$app"
    on_device am force-stop --user "$user" "$launcher"
fi
if [[ $manual -eq 1 ]]; then
    echo "One step is left, in the app itself, after it has downloaded its world map:"
    echo "  menu (three lines) -> Settings -> Save maps to -> Internal private storage -> OK"
    echo "Needed only for an image built before 2026-11-16: there Android kills the app ten seconds"
    echo "after every start-up, and the card turns red, while its maps are on shared storage."
fi
if [[ $restart -eq 1 ]]; then
    echo "Restart Android once (adb -s $serial reboot): until then the map card stays blank."
elif [[ $changed -eq 1 ]]; then
    echo "Done. The map card of the home screen shows Organic Maps."
else
    echo "Nothing had to be changed; the app and the launcher were left running."
fi
echo "On an image built before 20:42 UTC on 2026-11-16: use the map in the card or its icon in the dock, not its icon in the list of all apps."

