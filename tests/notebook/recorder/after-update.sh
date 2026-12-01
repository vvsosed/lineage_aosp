#!/bin/bash
# After the update with the Recorder built in: is the app (installed over adb before the
# update) still there with its permissions and recordings, and does Play open the music
# player without a chooser? Reads, then opens the list and taps Play on the first recording.
#   after-update.sh OUTDIR [ADDRESS]      (ADDRESS: localhost:5555 by default; a VM)
set -u
OUT="${1:?output directory}"; mkdir -p "$OUT"
S="${2:-localhost:5555}"
P=org.lineageos.recorder
a() { adb -s "$S" shell "$@"; }
pause() { python3 -I -c "import time; time.sleep($1)"; }
shot() { adb -s "$S" exec-out screencap -p > "$OUT/$1.png"; }

echo "== build"; a 'getprop ro.boot.slot_suffix; cut -d. -f1 /proc/uptime'
echo "== package"; a "dumpsys package $P" | grep -E "codePath=|versionCode=|flags=\[" | sort -u
a "pm path $P"
echo "== permissions of user 10"; a "dumpsys package $P" | grep -E "(RECORD_AUDIO|READ_PHONE_STATE|POST_NOTIFICATIONS): granted" | sort -u
echo "== default permissions file"; a 'ls -l /product/etc/default-permissions/'
echo "== recordings"; a "content query --user 10 --uri content://media/external/audio/media --projection _id:_display_name:_size:duration"
id=$(a "content query --user 10 --uri content://media/external/audio/media --projection _id" | grep -o -E "_id=[0-9]+" | head -n 1 | cut -d= -f2)
echo "== who opens an audio file (id ${id:-none})"
a "cmd package resolve-activity --user 10 --brief -a android.intent.action.VIEW -t audio/x-wav -d content://media/external/audio/media/${id:-1}" | tail -n 1
echo "== stub priorities"; a "cmd package query-activities --user 10 -a android.intent.action.VIEW -t audio/x-wav -d content://media/external/audio/media/${id:-1}" | grep -E "priority=|/\." | paste - - | sed 's/  */ /g'

echo "== Play from the list"
a 'su 0 sh -c "input keyevent KEYCODE_WAKEUP; logcat -c"'
a "am start --user 10 -n $P/.ListActivity" >/dev/null; pause 3; shot 1-list
a input tap 51 214; pause 3; shot 2-after-play
a "logcat -d" | grep -E "START u10|Displayed" | grep -v -E "adbd" | cut -c1-220
echo "top activity: $(a 'dumpsys activity activities' | grep -m1 -E 'topResumedActivity|mResumedActivity' | sed 's/^ *//')"
a input keyevent KEYCODE_BACK; pause 1; a input keyevent KEYCODE_BACK; pause 1; a input keyevent KEYCODE_HOME
echo "== crashes: $(a 'logcat -d -b crash | grep -c "FATAL EXCEPTION"' | tr -d '\r')"
