#!/usr/bin/env python3
"""Play a test clip in Gallery (Glimpse, Media3) and check picture and sound.

  playtest.py ADDRESS FILE [SECONDS [SEEK]]

FILE is a clip of ordertest's kind (frame number in ten bars at the top of the picture). It is
pushed to user 10's Download folder (the media index picks it up), opened with VIEW of its
media URI in org.lineageos.glimpse/.ViewActivity, and while it plays:
  - screenshots: the frame number on screen and the wall time of each, so the picture must
    advance in order at the clip's rate (23.976 a second here);
  - SurfaceFlinger's record of the video layer: how many distinct frames reached the screen;
  - the decoders Gallery's process created (media.metrics), and the audio tracks of
    audioflinger with their state.
With SEEK (a fraction such as 0.7) it taps the player's time bar there after a third of the
time, at fixed places of the VM's 1280x800 screen, and counts frames from 1.5 s after the tap.
Then Back, and the clip is deleted. For a test device only: it starts Gallery and stores a file.
"""
import io, re, subprocess, sys, time
from PIL import Image

ADDR = sys.argv[1]
SRC = sys.argv[2]
SECS = float(sys.argv[3]) if len(sys.argv) > 3 else 12
SEEK = float(sys.argv[4]) if len(sys.argv) > 4 else None
NAME = SRC.rsplit("/", 1)[-1]
DEV = "/storage/emulated/10/Download/" + NAME


def adb(*a, timeout=60, binary=False):
    r = subprocess.run(["adb", "-s", ADDR, *a], capture_output=True, timeout=timeout)
    return r.stdout if binary else r.stdout.decode(errors="replace")


def sh(cmd, timeout=60):
    return adb("shell", cmd, timeout=timeout)


def code(img, box):
    """Frame number from the bar band of the video rectangle box (l, t, r, b) of the screen."""
    l, t, r, b = box
    w, h = r - l, b - t
    y = t + int(h * 24 / 352)
    g = img.convert("L")
    v = 0
    for k in range(10):
        x = l + int((2 * k + 1) * w / 20)
        s = sum(g.getpixel((x + dx, y + dy)) for dx in (-3, 0, 3) for dy in (-3, 0, 3)) / 9
        if s > 128:
            v |= 1 << k
    return v


def video_layer():
    """Gallery's video layer: its name and where it is on the screen, from SurfaceFlinger."""
    d = sh("dumpsys SurfaceFlinger")
    name = re.search(r"Layer \[\d+\] (\S+ SurfaceView\[org\.lineageos\.glimpse[^\]]*\]\(BLAST\)#\d+)", d)
    box = None
    m = re.search(r"Output Layer \S+\([^)\n]*SurfaceView\[org\.lineageos\.glimpse[^\n]*\n(?:.*\n){0,20}?.*?"
                  r"displayFrame=\[(-?\d+) (-?\d+) (-?\d+) (-?\d+)\]", d)
    if m:
        box = tuple(int(x) for x in m.groups())
    return (name.group(1) if name else None), box


def main():
    # The shell user cannot reach user 10's storage, nor can root through its FUSE view: the
    # file goes to the lower file system with the folder's owner, and the media provider is
    # asked to index it.
    r = subprocess.run(["adb", "-s", ADDR, "push", SRC, "/data/local/tmp/" + NAME], capture_output=True,
                       text=True, timeout=300)
    print((r.stdout + r.stderr).strip().splitlines()[-1])
    low = "/data/media/10/Download/" + NAME
    sh(f"su 0 sh -c 'mv /data/local/tmp/{NAME} {low} && chown $(stat -c %u:%g /data/media/10/Download) {low}"
       f" && chmod 660 {low} && content call --user 10 --uri content://media --method scan_file --arg {DEV}'")
    mid = None
    for _ in range(20):
        q = sh(f"content query --user 10 --uri content://media/external/video/media "
               f"--projection _id:mime_type --where \"_display_name='{NAME}'\"")
        m = re.search(r"_id=(\d+), mime_type=(\S+)", q)
        if m:
            mid, mime = m.group(1), m.group(2)
            break
        time.sleep(1)
    if not mid:
        print("the media index has no entry for", NAME)
        return 1
    print(f"media id {mid}, type {mime}")
    sh("logcat -c")
    sh("input keyevent KEYCODE_WAKEUP")
    sh(f"am start --user 10 -a android.intent.action.VIEW -d content://media/external/video/media/{mid} "
       f"-t {mime} -n org.lineageos.glimpse/.ViewActivity")
    time.sleep(3)
    layer, box = video_layer()
    print("video layer:", layer, "on screen at", box)
    shots = []
    t0 = time.time()
    seek_at = None
    while time.time() - t0 < SECS:
        if SEEK is not None and seek_at is None and time.time() - t0 > SECS / 3:
            # What worked in the VM (1280x800): a tap on the picture shows the controls and leaves
            # the player paused; the time bar runs at y=572 from x=7 to x=1117; the middle button
            # then plays. uiautomator cannot dump this screen while the video plays ("could not
            # get idle state"), so the places are fixed.
            sh("input tap 640 400")
            time.sleep(1)
            sh(f"input tap {int(7 + 1110 * SEEK)} 572")
            time.sleep(0.8)
            sh("input tap 640 385")
            seek_at = time.time() - t0
            print(f"time bar tapped at {SEEK:.0%} at {seek_at:.1f} s")
            continue
        t = time.time()
        png = adb("exec-out", "screencap -p", binary=True)
        try:
            img = Image.open(io.BytesIO(png))
            img.load()
        except Exception:
            continue
        if box:
            shots.append((t - t0, code(img, box)))
    lat = sh(f"dumpsys SurfaceFlinger --latency '{layer}'") if layer else ""
    af = sh("dumpsys media.audio_flinger")
    players = sh("dumpsys audio")
    started = [l.strip() for l in players.splitlines() if "u/pid:10101" in l or ("state:started" in l and "usage=USAGE_MEDIA" in l)]
    log = sh("logcat -d -s MediaCodec CCodec ExoPlayerImpl MediaCodecRenderer MediaCodecAudioRenderer "
             "AudioTrack MediaCodecVideoRenderer StreamFormatChunk AudioCapabilities MediaCodecInfo")
    sh("input keyevent KEYCODE_BACK")
    time.sleep(1)
    sh("input keyevent KEYCODE_BACK")
    time.sleep(2)
    # A codec's record is written when it is released.
    metrics = sh("dumpsys media.metrics")
    for l in started:
        print("audio player:", l[:200])
    sh(f"su 0 rm /data/media/10/Download/{NAME}; su 0 content call --user 10 --uri content://media --method scan_file --arg {DEV}")

    print("screens (s, frame number):", " ".join(f"{t:.1f}:{c}" for t, c in shots))
    if seek_at and seek_at > 0:
        after = [s for s in shots if s[0] > seek_at + 1.5]
        before = [s for s in shots if s[0] < seek_at]
        print(f"  before the seek: last frame {before[-1][1] if before else None}; from 1.5 s after it:")
        shots = after
    if len(shots) > 2:
        back = sum(1 for (a, ca), (b, cb) in zip(shots, shots[1:]) if cb < ca and ca - cb < 512)
        (ta, ca), (tb, cb) = shots[1], shots[-1]
        n = (cb - ca) % 1024
        print(f"  {back} steps backwards; {n} frames in {tb - ta:.1f} s = {n / (tb - ta):.1f} a second")
    times = [int(l.split()[1]) for l in lat.splitlines()[1:] if len(l.split()) == 3 and l.split()[1] != "0"]
    times = [x for x in times if x < 10**17]
    if len(times) > 2:
        span = (times[-1] - times[0]) / 1e9
        print(f"video layer: {len(times)} frames presented in {span:.1f} s = {(len(times) - 1) / span:.1f} a second"
              f" (SurfaceFlinger keeps the last 127)")
    for rec in re.findall(r"\{codec,[^}]*glimpse[^}]*\}|\{codec,[^}]*1010\d+\)[^}]*\}", metrics):
        pass
    for rec in metrics.splitlines():
        if "{codec," in rec and re.search(r"u10_a\d+", rec):
            c = re.search(r"mediacodec\.codec=([^,]+)", rec)
            m2 = re.search(r"mediacodec\.mime=([^,]+)", rec)
            fr = re.search(r"mediacodec\.vencode\.frames=(\d+)", rec)
            print("decoder:", c and c.group(1), m2 and m2.group(1), fr and f"frames out {fr.group(1)}" or "")
    tracks = [l for l in af.splitlines() if re.search(r"^\s+\d+\s+\w+\s+\w+\s+\d+\s+", l) or "Track" in l]
    print("audioflinger tracks:", len([l for l in af.splitlines() if "u10_a" in l or "10101" in l]))
    for l in af.splitlines():
        if re.search(r"\b1010\d{3}\b", l) or "u10_a" in l:
            print("  ", l.strip()[:160])
    for l in log.splitlines():
        if re.search(r"Created component|audio/|Unsupported|exceeds|Failed|error|NoSupport|format tag", l, re.I):
            print("  log:", l[31:][:170])
    return 0


sys.exit(main())
