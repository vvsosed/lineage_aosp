#!/bin/bash
# Reads back the top bar's system monitor (patches/packages/apps/Car/SystemUI/0003) on a
# running device. Changes nothing; the only output file is a screenshot of the top bar.
# Usage: moncheck.sh ADDRESS[:PORT] OUTDIR
set -u
A=$1; case $A in *:*) ;; *) A=$A:5555;; esac
OUT=${2:-.}; mkdir -p "$OUT"
sh() { timeout 30 adb -s "$A" shell "$@"; }
# A root script goes in on stdin, so that adb does not take its quoting apart.
root() { printf '%s\n' "$1" | timeout 30 adb -s "$A" shell su 0 sh; }
echo "== build"; sh getprop ro.build.date; sh getprop ro.product.name
echo "== property"; sh getprop debug.systembar.monitor
echo "== labels"
root 'ls -dZ /sys/class/thermal /sys/devices/virtual/thermal; for z in /sys/class/thermal/thermal_zone*; do [ -e $z/type ] && echo "$z $(cat $z/type) $(cat $z/temp) $(ls -Z $z/temp | cut -d" " -f1)"; done; true'
echo "== SystemUI and its sampling thread (the kernel keeps 15 characters of a thread name)"
P=$(sh pidof com.android.systemui | tr -d '\r')
echo "systemui pid $P"
root "for t in /proc/$P/task/*; do c=\$(cat \$t/comm); [ \"\$c\" = SystemMonitorVi ] && echo \"thread \${t##*/} \$c\"; done; true"
sh dumpsys power | grep -E 'mWakefulness=|Display Power: state='
echo "== log of the view"
sh logcat -d -s SystemMonitorView:V | tail -5
echo "== refusals for platform_app (kernel log)"
root dmesg | grep 'avc:' | grep 'platform_app' | grep -E 'proc_stat|sysfs|thermal' | tail -5
echo "== refusals for platform_app (logcat)"
sh logcat -d | grep 'avc:' | grep 'platform_app' | grep -E 'proc_stat|sysfs|thermal' | tail -5
echo "== reference: memory and load as the shell sees them"
sh "grep -E '^(MemTotal|MemAvailable):' /proc/meminfo; head -1 /proc/stat; sleep 2; head -1 /proc/stat"
echo "== top bar"
timeout 20 adb -s "$A" exec-out screencap -p > "$OUT/full.png" && python3 -I -c '
import sys
from PIL import Image
im = Image.open(sys.argv[1]); h = 76 if im.size[0] >= 1920 else 64
im.crop((0, 0, im.size[0], h)).save(sys.argv[2])
print("top bar saved:", sys.argv[2], im.size)' "$OUT/full.png" "$OUT/topbar-$(date -u +%H%M%S).png" && rm -f "$OUT/full.png"
