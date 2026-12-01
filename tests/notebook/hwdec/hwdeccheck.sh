#!/usr/bin/env bash
# Hardware video decoding: what the device has (reads only; decodes nothing).
#   hwdeccheck.sh ADDRESS        (localhost for the VM)
set -u
A="$1"; [[ "$A" == *:* ]] || A="$A:5555"
DIR="$(cd "$(dirname "$0")" && pwd)"
a() { timeout 60 adb -s "$A" shell "$@" 2>&1 | tr -d '\r'; }
adb -s "$A" push "$DIR/codecprobe.dex" /data/local/tmp/codecprobe.dex >/dev/null || { echo "FAIL push"; exit 1; }
echo "== build: $(a getprop ro.build.date), slot $(a getprop ro.boot.slot_suffix), boot completed $(a getprop sys.boot_completed)"
echo "== codec stores"; a 'service list | grep IComponentStore'
echo "== FFmpeg service: pid $(a 'pidof android.hardware.media.c2-service-ffmpeg') ($(a 'su 0 sh -c "ls -l /proc/\$(pidof android.hardware.media.c2-service-ffmpeg)/exe 2>/dev/null"' | sed 's/.*-> //'))"
echo "== its properties"; a 'getprop | grep ffmpeg_codec2'
echo "== the probe (logcat, this boot)"; a 'logcat -d -b main -s FFMPEG_VAAPI:I | grep -v "^-"' | cut -c19- | head -12
echo "== libva (logcat)"; a 'logcat -d | grep -E "libva (info|error)"' | cut -c19- | sort -u | head -6
echo "== video decoders, in Android's order"; a 'CLASSPATH=/data/local/tmp/codecprobe.dex app_process / CodecProbe list'
echo "== media.player's list: owners"; a 'dumpsys media.player' | grep -A1 -E '^  Decoder "c2\.ffmpeg' | grep owner | sort | uniq -c
echo "== blocked system calls (logcat)"; a 'logcat -d | grep -E "blocked syscall"' | cut -c19- | head -5
echo "== refusals for mediacodec (kernel log)"; a 'su 0 dmesg' | grep 'avc:' | grep -E 'scontext=u:r:mediacodec:' | sed -E 's/.*avc: +//' | sort | uniq -c | head -10
echo "== crashes of the service"; a 'su 0 sh -c "ls -l /data/tombstones/ 2>/dev/null; grep -l c2-service-ffmpeg /data/tombstones/* 2>/dev/null"' | tail -6
echo "== process restarts (init)"; a 'su 0 dmesg' | grep -E "vendor.media.c2.ffmpeg" | tail -4
