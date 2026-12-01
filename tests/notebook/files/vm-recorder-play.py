#!/usr/bin/env python3
"""Plays a recording from the Recorder's own list in a test VM and says which app opened.

    vm-recorder-play.py [OUTPUT_DIRECTORY]          (the VM is localhost:5555)

For a VM only: it starts the Recorder, taps the button for its list and taps the first
recording there, as a user does. The VM needs at least one recording.

Right: the music player's small window (com.android.music/.AudioPreview) is on top and
a player has started. Wrong, and what the build of 10:37 UTC on 2026-11-19 did: the
Gallery opens with nothing in it. The Recorder's list asked for "audio/*", the Gallery's
viewer lists two audio types (stream playlists) and so answers that question, at a higher
priority than the music player. Opening the same file from the Files app was right all
along, because Files asks with the file's own type; so that test did not see it.

Exit code 0 only when the music player opened.
"""
import os
import re
import subprocess
import sys
import time

DEV = "localhost:5555"
RECORDER = "org.lineageos.recorder"
WANTED = "com.android.music/.AudioPreview"


def adb(*args, binary=False):
    r = subprocess.run(["adb", "-s", DEV, *args], stdin=subprocess.DEVNULL,
                       capture_output=True, text=not binary)
    return r.stdout


def sh(command):
    return adb("shell", command)


def nodes():
    xml = sh("su 0 rm -f /data/local/tmp/ui.xml; su 0 uiautomator dump /data/local/tmp/ui.xml"
             " >/dev/null 2>&1; su 0 cat /data/local/tmp/ui.xml 2>/dev/null")
    found = []
    for m in re.finditer(r"<node ([^>]*)/?>", xml):
        at = dict(re.findall(r'([a-z-]+)="([^"]*)"', m.group(1)))
        b = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", at.get("bounds", ""))
        if b:
            at["box"] = [int(v) for v in b.groups()]
            found.append(at)
    return found


def tap(node):
    x0, y0, x1, y1 = node["box"]
    sh(f"input tap {(x0 + x1) // 2} {(y0 + y1) // 2}")


def top():
    line = [l for l in sh("dumpsys activity activities").splitlines() if "topResumedActivity" in l]
    m = re.search(r"u10 (\S+)", line[0]) if line else None
    return m.group(1) if m else "?"


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else None
    if out:
        os.makedirs(out, exist_ok=True)
    print("build:", sh("getprop ro.build.date").strip(), "| slot", sh("getprop ro.boot.slot_suffix").strip())
    rows = sh("content query --user 10 --uri content://media/external/audio/media"
              " --projection _id:_display_name:mime_type:is_recording")
    recordings = [l for l in rows.splitlines() if "is_recording=1" in l]
    print(f"recordings in the media index: {len(recordings)}")
    if not recordings:
        print("RESULT: no recording to play (make one in the Recorder first)")
        return 2

    sh(f"input keyevent KEYCODE_WAKEUP; su 0 logcat -c; am force-stop --user 10 {RECORDER};"
       f" am start --user 10 -n {RECORDER}/.RecorderActivity")
    time.sleep(4)
    button = [n for n in nodes() if n.get("resource-id", "").endswith("openSoundListImageView")]
    if not button:
        print("RESULT: the Recorder's button for its list is not on the screen; top:", top())
        return 2
    tap(button[0])
    time.sleep(3)
    items = [n for n in nodes() if n.get("text", "").startswith("Sound record")]
    print(f"the Recorder's list: {top()}, {len(items)} recordings shown")
    if not items:
        print("RESULT: the list shows no recording")
        return 2
    print("tapping:", items[0]["text"])
    tap(items[0])
    time.sleep(4)

    now = top()
    if out:
        with open(os.path.join(out, "after-the-tap.png"), "wb") as f:
            f.write(adb("exec-out", "screencap", "-p", binary=True))
    asked = [l for l in sh("logcat -d").splitlines()
             if "START u10" in l and "android.intent.action.VIEW" in l]
    for line in asked[-1:]:
        m = re.search(r"typ=(\S+)", line)
        print("the Recorder asked for the type:", m.group(1) if m else "(none)")
    players = [l.strip() for l in sh("dumpsys audio").splitlines() if "state:started" in l]
    print("on top after the tap:", now)
    print("players that have started:", len(players))
    sh("input keyevent KEYCODE_BACK")
    time.sleep(1)
    sh("input keyevent KEYCODE_BACK")
    time.sleep(1)
    sh("input keyevent KEYCODE_HOME")
    crashes = sh("logcat -d -b crash").count("FATAL EXCEPTION")
    print("crashes:", crashes)
    if now == WANTED and players and not crashes:
        print("RESULT: the recording plays in the music player")
        return 0
    print(f"RESULT: wrong (wanted {WANTED} with a player started)")
    return 1


if __name__ == "__main__":
    sys.exit(main())
