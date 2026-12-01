#!/system/bin/sh
# On the tablet as root: every 0.5 s one line per amplifier with its status (0x01 SYSST, 0x02
# SYSINT, 0x10 HAGCST, 0x13 TEMP) and the sensed current and voltage (0x57 ISNDAT, 0x58 VSNDAT),
# into /data/local/tmp/awmon.log. Reads only. Stop: rm /data/local/tmp/awmon.run
touch /data/local/tmp/awmon.run
while [ -e /data/local/tmp/awmon.run ]; do
  t=$(date +%H:%M:%S.%N | cut -c1-12)
  for d in 0-0034 0-0035 0-0036 0-0037; do
    v=$(grep -E 'reg:0x(01|02|10|13|57|58)=' /sys/bus/i2c/devices/$d/reg | sed 's/reg:0x//' | tr '\n' ' ')
    echo "$t $d $v"
  done
  echo "$t fb=$(getprop debug.j606l.aw_feedback)"
  sleep 0.5
done >> /data/local/tmp/awmon.log 2>&1
