#!/usr/bin/env bash
# Test clips for test-ffmpeg-decode.sh, made with the PC's ffmpeg (no user file is used).
#   make-clips.sh DIR
# Video clips carry the frame number in a band of ten bars across rows 0-47 (bar k white = bit k),
# the way CodecProbe.code() reads it. Raw sound files come with a piece list of whole frames
# ("size timestamp_us" per line), the input of `CodecProbe audio`.
set -euo pipefail
D="${1:?usage: make-clips.sh DIR}"
mkdir -p "$D"
ff() { ffmpeg -hide_banner -loglevel error -y "$@"; }
bars="format=yuv420p,geq=lum='if(lt(Y,48),if(mod(floor(N/pow(2,floor(X*10/W))),2),235,16),lum(X,Y))':cb='cb(X,Y)':cr='cr(X,Y)'"

# Xvid-like: MPEG-4 Part 2 with two B-frames between references, FourCC XVID, 24 pictures a second.
ff -f lavfi -i "testsrc2=size=640x352:rate=24" -t 10 -vf "$bars" \
   -c:v mpeg4 -vtag XVID -bf 2 -q:v 4 -g 48 "$D/xvid-bf.mkv"
# Real Xvid (libxvid) with closed groups of pictures (the frame before each key frame is a P-frame), as
# Xvid encodes by default and as the user's films are: no B-frame after a key frame refers back.
ff -f lavfi -i "testsrc2=size=640x352:rate=24" -t 10 -vf "$bars" \
   -c:v libxvid -vtag XVID -bf 2 -q:v 4 -g 48 -flags +cgop "$D/xvid-cgop.mkv"   # FFmpeg's own mpeg4 encoder cannot close groups with B-frames
# MPEG-2 in a transport stream (Android's extractor does not open program streams).
ff -f lavfi -i "testsrc2=size=720x576:rate=25" -t 5 -vf "$bars" \
   -c:v mpeg2video -b:v 4M -bf 2 -g 25 -f mpegts "$D/mpeg2.ts"
ff -f lavfi -i "testsrc2=size=1280x720:rate=30" -t 5 -vf "$bars" \
   -c:v libx264 -profile:v high -pix_fmt yuv420p "$D/h264.mp4"
ff -f lavfi -i "testsrc2=size=640x360:rate=30" -t 5 -vf "$bars" \
   -c:v libvpx -b:v 1M "$D/vp8.webm"

# Sound: AC-3 5.1 (a different pitch on each channel), MP2 and MP3 stereo, 48 kHz, 5 s.
six="aevalsrc=sin(2*PI*300*t)|sin(2*PI*400*t)|sin(2*PI*500*t)|sin(2*PI*600*t)|sin(2*PI*80*t)|sin(2*PI*700*t):s=48000:c=5.1"
two="aevalsrc=sin(2*PI*440*t)|sin(2*PI*660*t):s=48000:c=stereo"
ff -f lavfi -i "$six" -t 5 -c:a ac3 -b:a 384k -f ac3 "$D/tone.ac3"
ff -f lavfi -i "$two" -t 5 -c:a mp2 -b:a 192k -f mp2 "$D/tone.mp2"
ff -f lavfi -i "$two" -t 5 -c:a libmp3lame -b:a 192k -write_xing 0 -id3v2_version 0 -f mp3 "$D/tone.mp3"
# In MP4 (MediaExtractor hands the codec its setup data): ALAC, which needs FFmpeg's atom header
# (the notebook's first build failed on it), and AAC, Android's own decoder over AIDL.
ff -f lavfi -i "$two" -t 5 -c:a alac "$D/alac.m4a"
ff -f lavfi -i "$two" -t 5 -c:a aac -b:a 128k "$D/aac.m4a"
for f in tone.ac3 tone.mp2 tone.mp3; do
    ffprobe -v error -select_streams a:0 -show_entries packet=size,pts_time -of csv=p=0 "$D/$f" \
        | awk -F, '{ printf "%d %d\n", $2, $1 * 1000000 + 0.5 }' > "$D/$f.list"
done
ls -l "$D"
