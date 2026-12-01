#!/usr/bin/env python3
"""Map card tests against a running car build (adb at localhost:5555).
   cardtest.py state | home | grid     prints the map task's mode, the task order and how white the card is"""
import re, subprocess, sys, time
from PIL import Image
import io, warnings
warnings.simplefilter("ignore")
A = ["adb", "-s", "localhost:5555"]
def sh(cmd, root=True):
    return subprocess.run(A + ["shell", ("su 0 " if root else "") + cmd], capture_output=True, text=True, timeout=60).stdout
def state(label):
    out = sh("dumpsys activity containers")
    tasks = []
    for line in out.splitlines():
        m = re.search(r"Task=(\d+) type=(\w+) mode=([\w-]+)", line)
        if m: tasks.append([m.group(1), m.group(2), m.group(3), ""])
        m = re.search(r"ActivityRecord\{\w+ u\d+ (\S+) t(\d+)\}", line)
        if m:
            for t in tasks:
                if t[0] == m.group(2): t[3] = m.group(1).split("/")[0].split(".")[-1]
    order = " > ".join(f"{t[3] or t[1]}({t[2]})" for t in tasks if t[3] or t[1] != "HOME")
    png = subprocess.run(A + ["exec-out", "screencap", "-p"], capture_output=True, timeout=60).stdout
    im = Image.open(io.BytesIO(png)).convert("RGB")
    px = list(im.crop((440, 200, 1240, 480)).getdata())
    white = sum(1 for p in px if min(p) > 245) / len(px)
    if len(sys.argv) > 2: im.save(sys.argv[2])
    print(f"{label}: card {white:.0%} white, {len(set(px))} colours; top first: {order}")
def tap(x, y): sh(f"input tap {x} {y}", root=False)
# a touch on a dimmed screen only brightens it: wake first
sh("input keyevent KEYCODE_WAKEUP", root=False); time.sleep(1)
what = sys.argv[1]
if what == "state":
    state("state")
elif what == "home":            # Home pressed while the home screen shows
    state("before"); sh("input keyevent KEYCODE_HOME", root=False); time.sleep(4); state("after the Home key on the home screen")
elif what == "homebutton":      # the dock's Home button (needs the mouse pointer away from the dock)
    state("before"); tap(56, 752); time.sleep(4); state("after the Home button on the home screen")
elif what == "grid":            # the maps app tapped in the list of all apps
    state("before"); sh("am start --user 10 -a com.android.car.carlauncher.ACTION_APP_GRID -f 0x24000000 >/dev/null", root=False); time.sleep(3)
    for attempt in range(4):
        sh("uiautomator dump /data/local/tmp/ui.xml >/dev/null 2>&1")
        xml = sh("cat /data/local/tmp/ui.xml")
        m = re.search(r'text="Maps"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
        if m: break
        sh("input touchscreen swipe 640 650 640 350 150", root=False); time.sleep(2)
    if not m: sys.exit("no 'Maps' entry found in the list of all apps")
    x, y = (int(m.group(1)) + int(m.group(3))) // 2, (int(m.group(2)) + int(m.group(4))) // 2 - 40
    print(f"tapping Maps at {x},{y}"); tap(x, y); time.sleep(5); state("after Maps in the list of all apps")
