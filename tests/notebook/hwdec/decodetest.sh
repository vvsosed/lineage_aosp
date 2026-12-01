#!/usr/bin/env bash
# Decode test clips through MediaCodec with the decoder Android picks and with Android's own
# software decoder, and the processor time each codec service used (utime+stime of its process).
#   decodetest.sh ADDRESS CLIPDIR_ON_DEVICE
set -u
A="$1"; [[ "$A" == *:* ]] || A="$A:5555"; D="$2"
a() { timeout 300 adb -s "$A" shell "$@" 2>&1 | tr -d '\r'; }
cpu() { a "su 0 sh -c 'p=\$(pidof $1); [ -n \"\$p\" ] && cut -d\" \" -f14,15 /proc/\$p/stat'" | awk '{print ($1+$2)*10}'; }
dec() { a "su 0 sh -c 'CLASSPATH=/data/local/tmp/codecprobe.dex app_process / CodecProbe decode $1 $2'" | tail -1; }
FF=android.hardware.media.c2-service-ffmpeg; SW=media.swcodec
declare -A SWNAME=([h264]=c2.android.avc.decoder [hevc]=c2.android.hevc.decoder [hevc10]=c2.android.hevc.decoder [vp8]=c2.android.vp8.decoder [vp9]=c2.android.vp9.decoder)
for f in $(a "ls $D"); do
    k="${f%%-*}"
    for which in picked software; do
        name=""; [[ $which == software ]] && name="${SWNAME[$k]:-}"
        [[ $which == software && -z "$name" ]] && { echo "$f: no software decoder named"; continue; }
        f0=$(cpu $FF); s0=$(cpu $SW)
        out=$(dec "$D/$f" "$name")
        f1=$(cpu $FF); s1=$(cpu $SW)
        echo "$which: $out  [cpu ms: ffmpeg service $(( ${f1:-0} - ${f0:-0} )), mediaswcodec $(( ${s1:-0} - ${s0:-0} ))]"
    done
done
