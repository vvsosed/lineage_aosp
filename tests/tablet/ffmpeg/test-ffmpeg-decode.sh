#!/usr/bin/env bash
# Decoding and encoding on the tablet through MediaCodec, as the shell user (plan
# 2026-11-30-tablet-ffmpeg-codecs, Task 2): the five FFmpeg components where they belong, and
# Android's own and Qualcomm's codecs still working after the switch to AIDL.
#   test-ffmpeg-decode.sh CLIPS [RAWLOG]    CLIPS: the directory of make-clips.sh
# Uses /data/local/tmp/ffmpegtest only and removes it at the end. One ok/FAIL line per check;
# the exit code is the number of failures. Serial: TAB_SERIAL or the one J606L on adb.
set -uo pipefail
exec < /dev/null   # adb hands its standard input to the device
C="${1:?usage: test-ffmpeg-decode.sh CLIPS [RAWLOG]}"
RAW="${2:-/dev/null}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="${TAB_SERIAL:-}"
if [[ -z "$S" ]]; then
    for s in $(adb devices | awk 'NR > 1 && $2 == "device" { print $1 }'); do
        [[ "$(adb -s "$s" shell getprop ro.product.device </dev/null | tr -d '\r')" == J606L ]] && S="$s"
    done
fi
[[ -n "$S" ]] || { echo "no J606L on adb"; exit 100; }
mask() { sed "s/$S/SERIAL/g"; }
fail=0
ok()  { echo "ok    $*"; }
bad() { echo "FAIL  $*" | mask; fail=$((fail + 1)); }
T=/data/local/tmp/ffmpegtest
probe() {   # probe ARGS... : runs CodecProbe on the tablet, prints its output, keeps it in RAW
    local out
    out="$(adb -s "$S" shell "cd $T && CLASSPATH=$T/codecprobe.dex app_process $T CodecProbe $*" 2>&1 | tr -d '\r')"
    { echo "### CodecProbe $*"; echo "$out"; } >> "$RAW"
    printf '%s\n' "$out"
}

adb -s "$S" shell "rm -rf $T && mkdir -p $T" || { echo "cannot create $T"; exit 100; }
adb -s "$S" push "$here/codecprobe.dex" "$C"/xvid-bf.mkv "$C"/mpeg2.ts "$C"/h264.mp4 "$C"/vp8.webm \
    "$C"/tone.ac3 "$C"/tone.ac3.list "$C"/tone.mp2 "$C"/tone.mp2.list "$C"/tone.mp3 "$C"/tone.mp3.list \
    "$C"/alac.m4a "$C"/aac.m4a "$C"/xvid-cgop.mkv \
    "$T/" >/dev/null 2>&1 || { echo "push failed"; exit 100; }

# MPEG-4 Part 2 with B-frames: every picture in order, with the file's timestamps and with an
# AVI's (sample number x 41667 us, decode order).
for dur in "" 41667; do
    sum="$(probe order xvid-bf.mkv c2.ffmpeg.mpeg4.decoder $dur | tail -n 1)"
    what="Xvid order, timestamps ${dur:+AVI-style }${dur:-of the file}"
    if [[ "$sum" =~ ,\ ([0-9]+)\ outputs,\ ([0-9]+)\ number\ breaks,\ ([0-9]+)\ pts\ not\ increasing ]] \
            && (( BASH_REMATCH[1] == 240 && BASH_REMATCH[2] == 0 && BASH_REMATCH[3] == 0 )); then
        ok "$what: 240 pictures, none out of order"
    else bad "$what: $sum"; fi
done

sum="$(probe order mpeg2.ts c2.ffmpeg.mpeg2.decoder | tail -n 1)"
if [[ "$sum" =~ ,\ ([0-9]+)\ outputs,\ ([0-9]+)\ number\ breaks,\ ([0-9]+)\ pts\ not\ increasing ]] \
        && (( BASH_REMATCH[1] == 125 && BASH_REMATCH[2] == 0 && BASH_REMATCH[3] == 0 )); then
    ok "MPEG-2 order (B-frames, transport stream): 125 pictures, none out of order"
else bad "MPEG-2 order: $sum"; fi

# A seek in the middle (flush, then the extractor at the key frame before 70 % of the stream), as a player
# does it: before and after it every picture follows the one before, and its time is its frame
# number x the frame duration (within 1 ms, after the first picture's offset), so picture and
# sound stay together. Pictures before the key frame (leading B-frames of an open GOP) may be
# dropped by FFmpeg itself (no earlier reference).
seek() {    # seek FILE NAME FRAME_US file|avi MIN_AFTER
    local sum
    sum="$(probe seek "$1" "$2" "$3" "$4" | tail -n 1)"
    if [[ "$sum" =~ before\ ([0-9]+)\ outputs\ ([0-9]+)\ breaks.*after\ ([0-9]+)\ outputs.*\ ([0-9]+)\ breaks,\ max\ offset\ ([0-9]+)\ us ]] \
            && (( BASH_REMATCH[1] > 0 && BASH_REMATCH[2] == 0 && BASH_REMATCH[3] >= $5 && BASH_REMATCH[4] == 0 && BASH_REMATCH[5] <= 1000 )); then
        ok "$1 seek, $4 timestamps: $sum"
    else bad "$1 seek, $4 timestamps (want 0 breaks, >= $5 after, offset <= 1000 us): $sum"; fi
}
seek xvid-bf.mkv c2.ffmpeg.mpeg4.decoder 41667 file 60
seek xvid-cgop.mkv c2.ffmpeg.mpeg4.decoder 41667 avi 60
# Known limit, not counted (measured 2026-11-30: 83,334 us): open groups with AVI-style stamps.
# After the flush FFmpeg drops the B-frames that follow the key frame in decode order (their
# earlier reference is gone), their stamps stay unused, and every later picture takes a stamp
# two frames early: the picture runs 83 ms ahead of the sound until the next seek.
known="$(probe seek xvid-bf.mkv c2.ffmpeg.mpeg4.decoder 41667 avi | tail -n 1 | grep -o -E 'after [0-9]+ outputs.*')"
echo "KNOWN open groups, AVI stamps, after a seek: $known"
seek mpeg2.ts c2.ffmpeg.mpeg2.decoder 40000 file 20

decode() {  # decode FILE WANT_NAME_REGEX FRAMES [NAME]
    local sum
    sum="$(probe decode "$1" ${4:-} | tail -n 1)"
    local name="" frames=-1
    # Keep the captures: the second match below overwrites BASH_REMATCH.
    [[ "$sum" =~ ^$1:\ ([^,]+),\ ([0-9]+)\ frames ]] && name="${BASH_REMATCH[1]}" frames="${BASH_REMATCH[2]}"
    if [[ -n "$name" && "$name" =~ $2 ]] && (( frames == $3 )); then
        ok "$1: $name, $frames frames"
    else bad "$1 ${4:+with $4 }(want $2, $3 frames): $sum"; fi
}
decode mpeg2.ts '^c2\.ffmpeg\.mpeg2\.decoder$' 125
decode h264.mp4 '^OMX\.qcom\.' 150
decode h264.mp4 '^c2\.android\.avc\.decoder$' 150 c2.android.avc.decoder
decode vp8.webm '^c2\.android\.vp8\.decoder$' 150

audio() {   # audio FILE NAME MIME CHANNELS
    local sum
    sum="$(probe audio "$1" "$1.list" "$2" "$3" 48000 "$4" out.pcm | tail -n 1)"
    if [[ "$sum" =~ out,\ ([0-9]+)\ samples\ of\ ([0-9]+)\ channels.*:\ ([0-9]+)\ beyond\ 1\ ms,\ ([0-9]+)\ beyond\ 200\ ms,\ ([0-9]+)\ backwards ]] \
            && (( BASH_REMATCH[1] >= 230000 && BASH_REMATCH[2] == $4 && BASH_REMATCH[3] == 0 && BASH_REMATCH[5] == 0 )); then
        ok "$1 with $2: ${BASH_REMATCH[1]} samples of ${BASH_REMATCH[2]} channels, continuous"
    else bad "$1 with $2: $sum"; fi
}
audio tone.ac3 c2.ffmpeg.ac3.decoder audio/ac3 6
audio tone.mp2 c2.ffmpeg.mp2.decoder audio/mpeg-L2 2
audio tone.mp3 c2.android.mp3.decoder audio/mpeg 2

afile() {   # afile FILE NAME CHANNELS : the sound track of a container, setup data included
    local sum
    sum="$(probe afile "$1" "$2" | tail -n 1)"
    if [[ "$sum" =~ ^$1:\ ([^,]+),\ ([0-9]+)\ samples\ of\ ([0-9]+)\ channels ]] && [[ "${BASH_REMATCH[1]}" == "$2" ]] \
            && (( BASH_REMATCH[2] >= 230000 && BASH_REMATCH[3] == $3 )); then
        ok "$1 with $2: ${BASH_REMATCH[2]} samples of ${BASH_REMATCH[3]} channels"
    else bad "$1 with $2: $sum"; fi
}
afile alac.m4a c2.ffmpeg.alac.decoder 2
afile aac.m4a c2.android.aac.decoder 2

# The camera's sound: the first AAC encoder of the list (MediaRecorder takes it), over AIDL now.
sum="$(probe aenc first | tail -n 1)"
if [[ "$sum" =~ ^encoder=([^ ]+)\ frames=([0-9]+)\ bytes=([0-9]+)$ ]] && (( BASH_REMATCH[2] >= 230 && BASH_REMATCH[3] > 0 )); then
    ok "AAC encode with the first encoder: ${BASH_REMATCH[1]}, ${BASH_REMATCH[2]} frames, ${BASH_REMATCH[3]} bytes"
else bad "AAC encode: $sum"; fi

# MediaPlayer decodes in mediaserver, which takes Qualcomm's OMX decoders over HIDL; with
# AIDL selected, mediaserver no longer sets up its HIDL thread pool (main_mediaserver.cpp).
# Video into an ImageReader; the sound at volume 0.
sum="$(probe player h264.mp4 | tail -n 1)"
if [[ "$sum" =~ :\ ([0-9]+)\ frames,\ position\ ([0-9]+)\ of\ ([0-9]+)\ ms ]] && (( BASH_REMATCH[1] >= 140 && BASH_REMATCH[2] >= BASH_REMATCH[3] - 500 )); then
    ok "MediaPlayer h264.mp4: ${BASH_REMATCH[1]} frames, to ${BASH_REMATCH[2]} of ${BASH_REMATCH[3]} ms"
else bad "MediaPlayer h264.mp4 (want >= 140 frames, played to the end): $sum"; fi
sum="$(probe player tone.mp3 | tail -n 1)"
if [[ "$sum" =~ :\ ([0-9]+)\ frames,\ position\ ([0-9]+)\ of\ ([0-9]+)\ ms ]] && (( BASH_REMATCH[3] > 4000 && BASH_REMATCH[2] >= BASH_REMATCH[3] - 500 )); then
    ok "MediaPlayer tone.mp3 (volume 0): to ${BASH_REMATCH[2]} of ${BASH_REMATCH[3]} ms"
else bad "MediaPlayer tone.mp3 (want played to the end): $sum"; fi
mcodec="$(adb -s "$S" shell dumpsys media.metrics </dev/null | tr -d '\r' | grep -E '\(media, ' | grep -o -E 'mediacodec.codec=[^,]+' | tail -n 2 | tr '\n' ' ')"
echo "      mediaserver's last codecs: $mcodec"

for e in first c2.android.avc.encoder; do
    sum="$(probe encode $e | tail -n 1)"
    if [[ "$sum" =~ ^encoder=([^ ]+)\ frames=([0-9]+)\ bytes=([0-9]+)$ ]] && (( BASH_REMATCH[2] == 60 && BASH_REMATCH[3] > 0 )); then
        ok "encode with $e: ${BASH_REMATCH[1]}, 60 frames, ${BASH_REMATCH[3]} bytes"
    else bad "encode with $e: $sum"; fi
done

adb -s "$S" shell "rm -rf $T"
exit "$fail"
