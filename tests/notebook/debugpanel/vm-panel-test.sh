#!/usr/bin/env bash
# The home screen's debug panel in the test VM: every button once, and who may ask its service.
# A TEST VM ONLY, at the laptop's size (VM_RES=1920x1080): it taps by position, crashes the
# Kitchen Sink app and deletes its data.
#   tests/notebook/debugpanel/vm-panel-test.sh [FOLDER FOR PICTURES]   (exit code = failures)
set -u
exec < /dev/null
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
pics="${1:-$(mktemp -d)}"; mkdir -p "$pics"
export ANDROID_SERIAL=localhost:5555
app=com.google.android.car.kitchensink launcher=com.android.car.carlauncher data=/data/user/10/$app
fails=0
check() { if [[ "$2" == $3 ]]; then echo "ok    $1"; else echo "FAIL  $1: '$2'"; fails=$((fails + 1)); fi; }
su0() { adb shell "su 0 sh -c '$*'" | tr -d '\r'; }
tap() { adb shell input tap "$1" "$2"; sleep "${3:-2}"; }
home() { adb shell input keyevent HOME; sleep 4; }
shot() { adb exec-out screencap -p > "$pics/$1.png"; }
# The map beside the panel: "white" is a card that lost it (docs/notes/car-map.md).
map() { adb exec-out screencap -p | magick png:- -crop 1400x850+460+100 +repage -format '%[fx:standard_deviation]' info: | awk '{print ($1 < 0.01) ? "white" : "map"}'; }
alive() { adb shell pidof $app | tr -d '\r'; }

[[ "$(adb shell getprop sys.boot_completed | tr -d '\r')" == 1 ]] || { echo "no VM that has started"; exit 1; }
[[ "$(adb shell getprop ro.boot.qemu | tr -d '\r')$(adb shell ls -d /sys/bus/virtio/devices/virtio0 2>/dev/null)" ]] || { echo "this is not a VM"; exit 1; }
[[ "$(adb shell wm size | grep -c 1920x1080)" == 1 ]] || { echo "the VM has to run with VM_RES=1920x1080"; exit 1; }
command -v magick > /dev/null || { echo "needs ImageMagick (magick)"; exit 1; }
[[ -f "$here/panelprobe.dex" ]] || { echo "run tests/build-dex.sh first"; exit 1; }

check "switched on by init on this machine" "$(adb shell getprop debug.carlauncher.debug_panel | tr -d '\r')" 1
check "the service runs" "$(adb shell getprop init.svc.tm1709-debugpanel | tr -d '\r')" running
check "log buffers of 4 MiB" "$(adb logcat -g -b main)" "*is 4 MiB*"
adb push "$here/panelprobe.dex" /data/local/tmp/ > /dev/null
probe='CLASSPATH=/data/local/tmp/panelprobe.dex app_process / SocketProbe'
check "root's shell may ask" "$(su0 "$probe \"stat 1000\"")" "answer: procs=*"
check "adb's shell may not" "$(adb shell "$probe 'stat 1000'" | tr -d '\r')" refused
check "adb's shell gets no log" "$(adb shell "$probe 'log all V 10'" | tr -d '\r')" refused

# The choice is made in the list once by hand or by position; here it is written, as it is kept.
su0 "am force-stop $app; mkdir -p /data/user/10/$launcher/shared_prefs"
su0 "echo \"<map><string name=\\\"package\\\">$app</string></map>\" > /data/user/10/$launcher/shared_prefs/debug_panel.xml; chown -R \$(stat -c %u:%g /data/user/10/$launcher) /data/user/10/$launcher/shared_prefs; restorecon -R /data/user/10/$launcher/shared_prefs; am force-stop $launcher"
sleep 10; home; shot 1-not-running
check "not running at first" "$(alive)" ""
tap 80 228 8; check "Restart starts it" "$(alive)" "?*"
home; first="$(alive)"; shot 2-running
tap 80 228 8; second="$(alive)"; check "Restart starts it again" "$([[ -n "$second" && "$first" != "$second" ]] && echo new)" new
su0 "am crash --user 10 $app"; sleep 2; home; sleep 5; shot 3-crashed
check "crashed" "$(adb shell dumpsys activity exit-info $app | grep -c 'reason=4')" "[1-9]*"
tap 80 228 8; home; su0 "mkdir -p $data/files; touch $data/files/mark"
tap 335 228; tap 1520 478; check "Clear data, cancelled" "$(su0 "ls $data/files/mark")" "*mark"
tap 335 228; shot 4-question; tap 1520 582 4; check "Clear data" "$(su0 "ls $data/files/mark 2>&1")" "*No such file*"
tap 80 228 8; home; tap 196 228 3; check "Stop" "$(alive)" ""
check "the map is there" "$(map)" map
tap 342 120 3; shot 5-media; check "the bar is kept" "$(su0 "grep -c small.*true /data/user/10/$launcher/shared_prefs/debug_panel.xml")" 1
adb shell cmd uimode night yes > /dev/null; sleep 4; shot 6-media-night; tap 342 120 4; shot 7-night
adb shell cmd uimode night no > /dev/null; sleep 4; shot 8-day
before="$(su0 "ls /data/media/10/Download" | grep -c '^log-')"
tap 340 298 5; check "the log screen opens" "$(adb shell dumpsys activity activities | grep -m1 ' ResumedActivity')" "*DebugLogActivity*"
shot 9-log; tap 1868 114 4; check "Save" "$(( $(su0 "ls /data/media/10/Download" | grep -c '^log-') - before ))" 1
tap 160 114 5; shot 10-log-all; tap 50 114 3
# At home the active app is the map in its card, not the launcher.
check "Back leads home" "$(adb shell dumpsys activity activities | grep -m1 ' ResumedActivity')" "*MapsActivity*"
check "the map is still there" "$(map)" map
tap 340 298 5; adb shell input keyevent BACK; sleep 4; check "and after the Back key" "$(map)" map
check "the launcher never crashed" "$(adb shell dumpsys activity exit-info $launcher | grep -cE 'reason=[4-7] ')" 0
old="$(adb shell pidof tm1709-debugpanel | tr -d '\r' | awk '{print $NF}')"
su0 "stop tm1709-debugpanel"; sleep 5; shot 11-no-service; su0 "start tm1709-debugpanel"; sleep 8; shot 12-service-back
check "the service starts again" "$(adb shell getprop init.svc.tm1709-debugpanel | tr -d '\r')" running
sleep 3; left="$(adb shell ps -A -o NAME,PPID | grep -c '^tm1709-debugpan' )"
check "few connections stay open" "$left" "[234]"
echo "failures: $fails   pictures: $pics"; exit "$fails"
