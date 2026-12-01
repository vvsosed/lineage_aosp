#!/bin/bash
# Test VM only: loads the processors, turns the screen off and on, and shows a battery by
# hand, taking a screenshot of the top bar at each step. Usage: vm-montest.sh OUTDIR
set -u
A=localhost:5555; OUT=$1; mkdir -p "$OUT"
sh() { timeout 30 adb -s "$A" shell "$@"; }
root() { printf '%s\n' "$1" | timeout 30 adb -s "$A" shell su 0 sh; }
shot() {
  timeout 20 adb -s "$A" exec-out screencap -p > "$OUT/full.png" && python3 -I -c '
import sys
from PIL import Image
Image.open(sys.argv[1]).crop((0, 0, 1280, 64)).save(sys.argv[2])' "$OUT/full.png" "$OUT/$1.png" && rm -f "$OUT/full.png" && echo "shot $1"
}
thread() {
  P=$(sh pidof com.android.systemui | tr -d '\r')
  n=$(root "for t in /proc/$P/task/*; do cat \$t/comm; done" | grep -c '^SystemMonitorVi')
  echo "sampling threads in SystemUI ($P): $n"
}
N=$(sh nproc | tr -d '\r')
echo "== idle"; thread; shot idle
echo "== $N busy loops for 12 s"
root "for i in \$(seq 1 $N); do (end=\$((\$(date +%s)+12)); while [ \$(date +%s) -lt \$end ]; do :; done) & done; true" &
python3 -I -c 'import time; time.sleep(6)'; shot busy-all
wait
echo "== 1 busy loop of $N for 12 s"
root "(end=\$((\$(date +%s)+12)); while [ \$(date +%s) -lt \$end ]; do :; done) & true" &
python3 -I -c 'import time; time.sleep(7)'; shot busy-one
wait
python3 -I -c 'import time; time.sleep(6)'; shot after-load
echo "== screen off"
sh input keyevent KEYCODE_SLEEP; python3 -I -c 'import time; time.sleep(4)'
sh dumpsys power | grep -m1 'mWakefulness='; thread
echo "== screen on"
sh input keyevent KEYCODE_WAKEUP; python3 -I -c 'import time; time.sleep(5)'
sh dumpsys power | grep -m1 'mWakefulness='; thread; shot screen-on
echo "== a battery by hand (37 %, on battery)"
sh cmd battery set present 1; sh cmd battery set level 37; sh cmd battery unplug
python3 -I -c 'import time; time.sleep(3)'; shot battery
sh cmd battery reset; python3 -I -c 'import time; time.sleep(3)'; shot battery-reset
echo "== log of the view"; sh logcat -d -s SystemMonitorView:V | tail -5
echo "== refusals for platform_app"; root "dmesg" | grep 'avc:' | grep platform_app | tail -5; echo "(end)"
