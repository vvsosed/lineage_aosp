#!/usr/bin/env bash
# The debug panel's log screen in the test VM: three cases that a review found on 2026-12-18
# (1, 3 and 4), and one that was met while those were repaired (2).
#   1  Pause, leave the screen, come back, Continue: new lines have to arrive again.
#   2  The service starts anew while the list is paused: Continue must not show every line twice.
#   3  The chosen app is not installed: everything is shown, from Info and not from Verbose
#      (from Verbose the screen's own drawing fills the log, a quarter of a processor core).
#   4  The app is removed and installed again while the screen is open: its lines come under
#      another user id and still have to arrive. Only with an APK.
# A TEST VM ONLY: it starts the launcher anew several times and installs and removes the APK's
# app. The app under test that was chosen is put back at the end.
#   tests/notebook/debugpanel/vm-logscreen-test.sh [APK of an app that is not installed]
#   (exit code = failures)
set -u
exec < /dev/null
export ANDROID_SERIAL=localhost:5555
launcher=com.android.car.carlauncher sink=com.google.android.car.kitchensink
screen=$launcher/.homescreen.debug.DebugLogActivity
prefs=/data/user/10/$launcher/shared_prefs kept=/data/local/tmp/debug_panel.kept
apk="${1:-}"
fails=0
run="$(date +%s)"    # in every line that this run writes: the log keeps those of earlier runs
check() { if [[ "$2" == $3 ]]; then echo "ok    $1"; else echo "FAIL  $1: '$2'"; fails=$((fails + 1)); fi; }
su0() { adb shell "su 0 sh -c '$*'" | tr -d '\r'; }
home() { adb shell input keyevent HOME; sleep 4; }
# "white": the card beside the panel has lost its map (docs/notes/car-map.md).
map() { adb exec-out screencap -p | magick png:- -crop 1400x850+460+100 +repage -format '%[fx:standard_deviation]' info: | awk '{print ($1 < 0.01) ? "white" : "map"}'; }
# The launcher reads the choice when it starts. A launcher that is started anew can lose the
# map in its card for the rest of the boot (seen at the fourth such start of one boot): that
# is said, and is not a failure of this test.
restart() {
    su0 "chown -R \$(stat -c %u:%g /data/user/10/$launcher) $prefs; restorecon -R $prefs 2> /dev/null; am force-stop $launcher"
    sleep 10; home
    [[ "$(map)" == map ]] || echo "NOTE  the map card is white after this start of the launcher: start the VM anew before another test of the home screen"
}
choose() {
    [[ "$(su0 "cat $prefs/debug_panel.xml 2> /dev/null")" == *">$1</string>"* ]] && return
    su0 "mkdir -p $prefs; echo \"<map><string name=\\\"package\\\">$1</string></map>\" > $prefs/debug_panel.xml"
    restart
}
open_log() { su0 "am start --user 10 -n $screen" > /dev/null 2>&1; sleep 5; }
# The screen as uiautomator sees it. It writes nothing while the screen keeps changing, and
# each of these commands is a line in the log itself: some tries.
ui() {
    local try
    for try in 1 2 3 4 5; do
        adb shell 'rm -f /data/local/tmp/ui.xml; uiautomator dump /data/local/tmp/ui.xml > /dev/null 2>&1; cat /data/local/tmp/ui.xml 2> /dev/null' | grep . && return
        sleep 2
    done
}
node() { python3 -I -c '
import re, sys
what, ident = sys.argv[1:3]
m = re.search(r"<node[^>]*resource-id=\"[^\"]*:id/%s\"[^>]*>" % ident, sys.stdin.read())
if not m: print("?"); sys.exit()
if what == "text": print(re.search(r" text=\"([^\"]*)\"", m.group(0)).group(1))
else:
    a, b, c, d = map(int, re.search(r"bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"", m.group(0)).groups())
    print((a + c) // 2, (b + d) // 2)' "$@"; }
text_of() { ui | node text "$1"; }
tap_on() { local at; at="$(ui | node centre "$1")"; [[ "$at" == "?" ]] && return; adb shell input tap $at; sleep 2; }
uid_of() { adb shell pm list packages -U --user 10 "$1" | tr -d '\r' | grep -E "^package:$1 " | sed 's/.*uid://'; }
# A line in the log as if the app had written it.
say() { su0 "su $1 log -p i -t PanelTest $2"; }
# Processor time of the launcher in 10 s, in hundredths of a second.
ticks() {
    local pid a b
    pid="$(adb shell pidof $launcher | tr -d '\r')"
    a="$(adb shell "cat /proc/$pid/stat" | awk '{print $14 + $15}')"; sleep 10
    b="$(adb shell "cat /proc/$pid/stat" | awk '{print $14 + $15}')"; echo $((b - a))
}

[[ "$(adb shell getprop sys.boot_completed | tr -d '\r')" == 1 ]] || { echo "no VM that has started"; exit 1; }
[[ "$(adb shell getprop ro.boot.qemu | tr -d '\r')$(adb shell ls -d /sys/bus/virtio/devices/virtio0 2>/dev/null)" ]] || { echo "this is not a VM"; exit 1; }
[[ "$(adb shell getprop debug.carlauncher.debug_panel | tr -d '\r')" == 1 ]] || { echo "the debug panel is off"; exit 1; }
[[ "$(adb shell wm size | grep -c 1920x1080)" == 1 ]] || { echo "the VM has to run with VM_RES=1920x1080"; exit 1; }
command -v magick > /dev/null || { echo "needs ImageMagick (magick)"; exit 1; }
su0 "rm -f $kept; cp $prefs/debug_panel.xml $kept 2> /dev/null"

echo "== 1: Pause, leave, come back, Continue"
choose $sink; su0 "am force-stop $sink"; uid="$(uid_of $sink)"
open_log; say "$uid" "before-pause-$run"; sleep 2
check "the line of the app is in the list" "$(ui | grep -c "PanelTest: before-pause-$run")" 1
tap_on debug_panel_pause; check "paused" "$(text_of debug_panel_pause)" "Continue"
home; open_log; check "still paused after coming back" "$(text_of debug_panel_pause)" "Continue"
check "and the list is as it was" "$(ui | grep -c "PanelTest: before-pause-$run")" 1
tap_on debug_panel_pause; check "continued" "$(text_of debug_panel_pause)" "Pause"
say "$uid" "after-continue-$run"; sleep 3
check "a line written after Continue arrives" "$(ui | grep -c "PanelTest: after-continue-$run")" 1

echo "== 2: the service starts anew while the list is paused"
lines() { text_of debug_panel_state | sed 's/[^0-9].*//'; }
before="$(lines)"; tap_on debug_panel_pause
su0 "stop tm1709-debugpanel"; sleep 2; su0 "start tm1709-debugpanel"; sleep 8
check "the lines of the new connection wait" "$(text_of debug_panel_state)" "$before lines, paused, [1-9]* more waiting"
tap_on debug_panel_pause; after="$(lines)"
check "Continue shows each line once ($before lines before, $after after)" "$((after >= before && after <= before + 5))" 1
adb shell input keyevent BACK; sleep 3

echo "== 3: the chosen app is not installed"
choose com.example.notinstalled
open_log; sleep 3
check "everything is shown from Info" "$(text_of debug_panel_level)" "*Info*"
# Measured in the VM: 35 to 81 from Info (each new line is a new picture), about 200 from Verbose.
spent="$(ticks)"; check "the launcher is quiet with that screen open ($spent of 1000 in 10 s)" "$((spent < 130))" 1
adb shell input keyevent BACK; sleep 3

echo "== 4: installed anew with the screen open"
if [[ -z "$apk" ]]; then
    echo "skip  no APK given"
else
    apps() { adb shell pm list packages --user 10 | tr -d '\r' | sort; }
    before="$(apps)"; adb install --user 10 "$apk" > /dev/null
    name="$(comm -13 <(echo "$before") <(apps) | sed 's/^package://')"; first="$(uid_of "$name")"
    if [[ -z "$first" ]]; then
        echo "FAIL  the APK has to be of one app that is not installed yet: '$name'"; fails=$((fails + 1))
    else
        choose "$name"; open_log; say "$first" "first-uid-$run"; sleep 2
        check "a line under the first user id" "$(ui | grep -c "PanelTest: first-uid-$run")" 1
        adb uninstall --user 10 "$name" > /dev/null; adb install --user 10 "$apk" > /dev/null; second="$(uid_of "$name")"
        check "another user id" "$([[ -n "$second" && "$first" != "$second" ]] && echo other)" other
        sleep 3; say "$second" "second-uid-$run"; sleep 3
        check "a line under the new user id arrives" "$(ui | grep -c "PanelTest: second-uid-$run")" 1
        adb shell input keyevent BACK; sleep 3
        adb uninstall --user 10 "$name" > /dev/null
    fi
fi

if [[ "$(su0 "cmp $kept $prefs/debug_panel.xml 2>&1")" ]]; then
    su0 "rm -f $prefs/debug_panel.xml; cp $kept $prefs/debug_panel.xml 2> /dev/null"; restart
fi
su0 "rm -f $kept"
check "the launcher never crashed" "$(adb shell dumpsys activity exit-info $launcher | grep -cE 'reason=[4-7] ')" 0
echo "failures: $fails"; exit "$fails"
