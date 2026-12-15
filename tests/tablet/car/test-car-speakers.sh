#!/usr/bin/env bash
# The four speaker amplifiers in the landscape arrangement at every playback (amplifier library
# device/arm64_tablet/J606L/amplifier): their DSP starts each playback at spin_0 (portrait; the user
# heard both channels from the middle) and the car's display never turns, so the arrangement has
# to be sent at every start. Plays silence (no sound) twice, with the speakers' DSP stopped in
# between, and reads aw882xx_spin_switch during each: want spin_270 (speaker_spin_90, what the
# tablet build has when held this way). Needs adb root (rooted debugging) and
# /data/local/tmp/stereotone.dex (../speakers/StereoTone.java). Exit code = failures.
set -uo pipefail
exec < /dev/null
S="$(adb devices | awk 'NR > 1 && $2 == "device" { print $1; exit }')"
[[ -n "$S" ]] || { echo "no adb device"; exit 100; }
[[ "$(adb -s "$S" shell id -u | tr -d '\r')" == 0 ]] || { echo "needs adb root"; exit 100; }
fails=0
for n in 1 2; do
    # wait until the DSP is stopped (a read fails: the driver reports spin_0 and logs it)
    for i in $(seq 1 30); do
        adb -s "$S" shell 'dmesg -c >/dev/null; tinymix aw882xx_spin_switch >/dev/null; dmesg | grep -q "read spin failed"' && break
        sleep 1
    done
    got="$(adb -s "$S" shell '(CLASSPATH=/data/local/tmp/stereotone.dex app_process / StereoTone 1 0.0 >/dev/null 2>&1 &); sleep 2; tinymix aw882xx_spin_switch' | tr -d '\r' | grep -o '>spin_[0-9]*' | tr -d '>')"
    if [[ "$got" == spin_270 ]]; then echo "ok    playback $n: $got"; else echo "FAIL  playback $n: '$got', want spin_270"; fails=$((fails + 1)); fi
    sleep 7   # the rest of the silent round
done
exit "$fails"
