#!/bin/bash
# Drives the camera app in a test VM whose camera is vcam.py, and checks what comes out:
# the picture on the screen, a photo and a video, each against vcam.py's test pattern.
#
#     vm-camtest.sh OUTPUT_DIRECTORY          (the VM is localhost:5555)
#
# For the VM only: it taps (positions of a 1280x800 screen), switches the app's mode and
# records. The VM has to run with software rendering (vm-run.sh --no-gl and the image's
# "software rendering" boot entry): with QEMU's GPU acceleration the host's renderer
# rejects a command of Android's display service as soon as the camera's picture is shown,
# and the screen is white or black from then on.
# Needs ffprobe and ffmpeg on the PC, and pattern.py next to this script.
set -u
out="${1:?usage: vm-camtest.sh OUTPUT_DIRECTORY}"
here="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$out"
a() { adb -s localhost:5555 "$@" < /dev/null; }
pause() { python3 -I -c "import time; time.sleep($1)"; }
app=org.lineageos.aperture
fail=0
say() { echo "$@"; }
bad() { echo "FAILED: $*"; fail=1; }

say "cameras: $(a shell 'dumpsys media.camera' | grep -E 'Number of camera devices' | tr -d '\r')"
crashes_before=$(a shell 'logcat -d -b crash' | grep -c "Process: $app")

# 1. the app's picture on the screen
a shell "input keyevent KEYCODE_WAKEUP; am force-stop --user 10 $app; am start --user 10 -n $app/.CameraActivity" > /dev/null
pause 8
a shell 'input tap 552 664'             # PHOTO (the app remembers its last mode)
pause 5
a exec-out screencap -p > "$out/preview.png"
if python3 -I "$here/pattern.py" "$out/preview.png" 333 0 948 461 | tail -1 | grep -qx pattern; then
    say "preview: the test pattern is on the screen"
else
    bad "preview: no test pattern on the screen ($out/preview.png)"
fi
say "    $(a shell 'dumpsys media.camera' | grep -E 'Current V4L2 format' | tr -d '\r' | head -1)"

# 2. a photo
last() { a shell "content query --user 10 --uri content://media/external/$1/media --projection _data" | tr -d '\r' | sed -n 's/.*_data=//p' | tail -1; }
before=$(last images)
a shell 'input tap 640 586'
pause 6
photo=$(last images)
if [[ -n "$photo" && "$photo" != "$before" ]]; then
    a exec-out su 0 cat "${photo/\/storage\/emulated\//\/data\/media\/}" > "$out/photo.jpg"
    if python3 -I "$here/pattern.py" "$out/photo.jpg" | tail -1 | grep -qx pattern; then
        say "photo: $photo, $(stat -c %s "$out/photo.jpg") bytes, shows the test pattern"
    else
        bad "photo: $photo does not show the test pattern"
    fi
else
    bad "photo: no new picture in the media index"
fi

# 3. a video of about 8 seconds
before=$(last video)
a shell 'input tap 640 664'             # VIDEO
pause 6
say "    video mode: $(a shell 'dumpsys media.camera' | grep -E 'Current V4L2 format' | tr -d '\r' | head -1)"
a shell 'input tap 640 586'
pause 8
a shell 'input tap 640 586'
pause 6
video=$(last video)
if [[ -n "$video" && "$video" != "$before" ]]; then
    a exec-out su 0 cat "${video/\/storage\/emulated\//\/data\/media\/}" > "$out/video.mp4"
    info=$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_name,width,height,nb_frames,duration -of csv=p=0 "$out/video.mp4")
    audio=$(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name,sample_rate -of csv=p=0 "$out/video.mp4")
    say "video: $video, picture $info, sound $audio"
    ffmpeg -v error -y -ss 3 -i "$out/video.mp4" -frames:v 1 "$out/video-frame.png"
    # The video is the middle 4:3 part of the 16:9 picture: six of the eight bars.
    cols=$(python3 -I "$here/pattern.py" "$out/video-frame.png" | head -1 | sed 's/.*columns: //')
    say "    colours across one frame: $cols"
    frames=$(cut -d, -f5 <<< "$info"); secs=$(cut -d, -f4 <<< "$info")
    python3 -I - "$frames" "$secs" <<'EOF' || fail=1
import sys
frames, secs = float(sys.argv[1]), float(sys.argv[2])
rate = frames / secs
print(f"    {rate:.1f} pictures a second")
sys.exit(0 if rate > 25 else 1)
EOF
else
    bad "video: no new file in the media index"
fi

a shell 'input tap 552 664'             # back to PHOTO, the mode the app starts in next time
pause 3
a shell 'input keyevent KEYCODE_HOME'
crashes_after=$(a shell 'logcat -d -b crash' | grep -c "Process: $app")
if (( crashes_after > crashes_before )); then
    bad "the camera app crashed $((crashes_after - crashes_before)) time(s)"
    a shell 'logcat -d -b crash' | grep -E "Exception|Caused by" | tail -3 | cut -c1-200
fi
(( fail )) && { echo "RESULT: failed"; exit 1; }
echo "RESULT: preview, photo and video are right"
