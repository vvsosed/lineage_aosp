#!/usr/bin/env bash
# Host side, after fwrestart.sh: the volume failures since the restart, a track's volumes while
# a pulsed tone plays, and the pulses as the microphone hears them (SoundCheck, UNPROCESSED).
#   fwmeasure.sh OUTFILE
set -uo pipefail
exec < /dev/null
out="$1"; A=(adb -s "${TAB_SERIAL:?set TAB_SERIAL}")
since="$("${A[@]}" shell 'sed -n "s/^since=//p" /data/local/tmp/fwrestart.log' | tr -d '\r')"
{
  echo "== fwrestart.log"; "${A[@]}" shell cat /data/local/tmp/fwrestart.log
  echo "== since $since: volume init failures $("${A[@]}" shell "logcat -d -T '$since' | grep -c 'Failed to init min/max'" | tr -d '\r'), checkAndSetVolume failures $("${A[@]}" shell "logcat -d -T '$since' | grep -c 'checkAndSetVolume failed'" | tr -d '\r')"
  echo "== media volume: $("${A[@]}" shell 'cmd media_session volume --stream 3 --get' | tr -d '\r' | grep -m1 -i volume)"
  "${A[@]}" shell 'SOURCE=9 CLASSPATH=/data/local/tmp/soundcheck.dex app_process / SoundCheck 1000 6 0.25' > "$out.sc" 2>&1 &
  sleep 3
  echo "== track lines 3 s into the tone (G db, L, R, VS, PortVol dB)"
  "${A[@]}" shell dumpsys media.audio_flinger | grep -E '^ +[A-Z ]* +[0-9]+ +yes +[0-9]+/' | cut -c1-170
  wait
  echo "== SoundCheck"; grep -E 'RESULT|PULSES' "$out.sc"
} > "$out" 2>&1
cat "$out"
