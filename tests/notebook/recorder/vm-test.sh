#!/bin/bash
# The Recorder app in a VM that runs the notebook's car image: install (unless "noinstall"),
# first start with its permission question, a 6 s recording, the list, playback.
# The headless VM's sound card has no backend (-audiodev none): the recording is silence,
# and nothing of the PC's microphone reaches it.
#   vm-test.sh OUTDIR [APK|noinstall]
set -u
OUT="${1:?output directory}"; mkdir -p "$OUT"
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
APK="${2:-$AOSP_OUT/target/product/tm1709_car/product/app/Recorder/Recorder.apk}"
S=localhost:5555
P=org.lineageos.recorder
a() { adb -s "$S" shell "$@"; }
pause() { python3 -I -c "import time; time.sleep($1)"; }
shot() { adb -s "$S" exec-out screencap -p > "$OUT/$1.png"; }
# Centre of the first node whose text or resource-id matches $1 (a Python regex).
node() {
    a 'su 0 uiautomator dump /data/local/tmp/ui.xml >/dev/null 2>&1; su 0 cat /data/local/tmp/ui.xml' |
    python3 -I -c '
import re, sys
pat = re.compile(sys.argv[1])
for n in re.finditer(r"<node [^>]*>", sys.stdin.read()):
    s = n.group(0)
    t = re.search(r"text=\"([^\"]*)\"", s).group(1)
    r = re.search(r"resource-id=\"([^\"]*)\"", s).group(1)
    if pat.search(t) or pat.search(r):
        b = list(map(int, re.findall(r"\d+", re.search(r"bounds=\"([^\"]*)\"", s).group(1))))
        print((b[0] + b[2]) // 2, (b[1] + b[3]) // 2); break
' "$1"
}
tap() { local xy; xy=$(node "$1"); if [[ -n $xy ]]; then a input tap $xy; echo "tapped '$1' at $xy"; else echo "NOT FOUND: '$1'"; fi; }

a 'su 0 sh -c "input keyevent KEYCODE_WAKEUP; logcat -c"'
if [[ $APK != noinstall ]]; then
    echo "== install $APK"; adb -s "$S" install -r "$APK"
fi
echo "== package"; a "dumpsys package $P" | grep -E "versionName|codePath=|flags=\[|RECORD_AUDIO" | sort -u | head -n 8
echo "== in the app list"; a "cmd package query-activities --user 10 -a android.intent.action.MAIN -c android.intent.category.LAUNCHER" | grep -c "$P"

echo "== first start"; a "am start -W --user 10 -n $P/.RecorderActivity" | grep -E "Status|TotalTime"
pause 3; shot 1-first-start
tap 'While using the app|Allow|ALLOW'; pause 2; shot 2-after-permission
tap 'While using the app|Allow|ALLOW'; pause 2
echo "permission now: $(a "dumpsys package $P" | grep -o -E 'RECORD_AUDIO: granted=[a-z]+' | sort -u | tr '\n' ' ')"

echo "== record 6 s"; tap 'floatingActionButton'; pause 6; shot 3-recording
tap 'floatingActionButton'; pause 3; shot 4-stopped
echo "== files"; a "su 0 ls -l '/storage/emulated/10/Recordings/Sound records/'"
a "content query --user 10 --uri content://media/external/audio/media --projection _display_name:relative_path:duration:_size" | tail -n 3

echo "== list and playback"; tap 'openSoundListImageView'; pause 2; shot 5-list
tap '\.(m4a|ogg|wav)|Sound record|[0-9]{2}:[0-9]{2}'; pause 3; shot 6-playback
a 'dumpsys media_session' | grep -E "state=PlaybackState|package=" | head -n 6
a 'dumpsys audio' | grep -E "player piid|state:started" | head -n 4
a "input keyevent KEYCODE_BACK"; pause 1; a "input keyevent KEYCODE_BACK"; pause 1; a "input keyevent KEYCODE_HOME"

echo "== log"; a "logcat -d" | grep -E "$P|AudioRecord|MediaRecorder|SoundRecorder|AndroidRuntime" | grep -v -E "adbd|uiautomator" | cut -c1-200 | tail -n 40
echo "== crashes: $(a 'logcat -d -b crash | grep -c "FATAL EXCEPTION"' | tr -d '\r')"
