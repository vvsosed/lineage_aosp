#!/bin/bash
# After the update with the microphone gain path: health of the new path, the odd inputs of
# the plan's Review Focus, and restarts of the parser and of the audio service. For the test
# VM (AC97: "Capture Volume" 0-15, no boost control).
#   vm-tests.sh [ADDRESS]      (localhost:5555 by default)
set -u
S="${1:-localhost:5555}"
a() { adb -s "$S" shell "$@" | tr -d '\r'; }
pause() { python3 -I -c "import time; time.sleep($1)"; }
probe() { a "su 0 sh -c 'CLASSPATH=/data/local/tmp/micgain.dex app_process / MicGainProbe $1 \"$2\"'"; }
pid_of() { a "pidof $1" | awk '{print $1}'; }
PARSER=tm1709-audio-parameters
HAL=android.hardware.audio.service-aidl.mainline

echo "== build"; a 'getprop ro.build.date; getprop ro.boot.slot_suffix; getprop ro.audio.ihaladaptervendorextension_enabled'
echo "== service"; a 'service check android.media.audio.IHalAdapterVendorExtension/default'
echo "== processes"; a "ps -AZ | grep -E 'tm1709-audio|audio.service-aidl.mainline|audioserver'"
as1=$(pid_of audioserver); pause 30; as2=$(pid_of audioserver)
[ -n "$as1" ] && [ "$as1" = "$as2" ] && echo "PASS audioserver steady ($as1)" || echo "FAIL audioserver pid '$as1' then '$as2'"
echo "== denials (parser, gain property)"; a 'su 0 dmesg | grep -E "avc: denied" | grep -E "tm1709_audio|mic_gain|IHalAdapter" | head -n 5; logcat -d | grep -E "avc: denied" | grep -E "tm1709_audio|mic_gain|IHalAdapter" | head -n 5'
echo "== TimeCheck / aborts"; a 'logcat -d | grep -E "TimeCheck|timeout.*IHalAdapter|waitForService" | grep -v adbd | head -n 5'
echo "== logs of the path"; a 'logcat -d | grep -E "tm1709_AudioParams|MainlineAudio_MicGain|mic_gain" | grep -v adbd | tail -n 8'

echo "== odd inputs"
p1=$(pid_of $PARSER)
range=$(probe get mainline_mic_level_range); echo "range: $range"
max=$(sed -n 's/.*mainline_mic_level_range=[^,]*,\([^,]*\),.*/\1/p' <<< "$range")
before=$(probe get mainline_mic_level); echo "level before: $before"
probe set "mainline_mic_level=abc" >/dev/null
after=$(probe get mainline_mic_level)
[ -n "$before" ] && [ "$after" = "$before" ] && echo "PASS 'abc' ignored ($after)" || echo "FAIL 'abc': '$before' then '$after'"
probe set "mainline_mic_level=99" >/dev/null
v=$(probe get mainline_mic_level)
[ -n "$max" ] && [ "$v" = "[mainline_mic_level=$max]" ] && echo "PASS 99 clamped to $max" || echo "FAIL 99: '$v' (max '$max')"
probe set "foo=bar" >/dev/null; probe set "screen_state=on" >/dev/null
p2=$(pid_of $PARSER)
[ -n "$p1" ] && [ "$p1" = "$p2" ] && echo "PASS parser alive after odd keys ($p1)" || echo "FAIL parser pid '$p1' then '$p2'"

echo "== parser killed"
a "su 0 kill $p2"; pause 6
p3=$(pid_of $PARSER); v=$(probe get mainline_mic_level)
[ -n "$p3" ] && [ "$p3" != "$p2" ] && [ "$v" = "[mainline_mic_level=$max]" ] && echo "PASS parser back ($p3), answer $v" || echo "FAIL parser '$p3', answer '$v'"
as3=$(pid_of audioserver); echo "audioserver: $as2 -> $as3"

echo "== audio service killed (level stored: $max)"
h1=$(pid_of $HAL); a "su 0 kill $h1"; pause 12
h2=$(pid_of $HAL); raw=$(a 'su 0 tinymix -D 0 "Capture Volume"')
echo "audio service: $h1 -> $h2; $raw; stored: $(a 'su 0 getprop persist.vendor.audio.mainline.mic_level_db')"
grep -q "Capture Volume: 15 15" <<< "$raw" && [ -n "$h2" ] && [ "$h2" != "$h1" ] && echo "PASS stored level applied after the restart" || echo "FAIL after the restart"
v=$(probe get mainline_mic_level); echo "answer after the restart: $v"
echo "== crashes: $(a 'logcat -d -b crash | grep -c "FATAL EXCEPTION"')"
