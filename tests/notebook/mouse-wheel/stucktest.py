"""Does Google Maps' map renderer stop after a pinch that ends in a given way?

Seen on 2026-11-18 in the VM: after some pinches a click on a place leaves the map black and
the app's panels frozen in the middle of their transition, while the view tree has moved on.
The map's surface then gets no new frames. This script injects a pinch (Pinch.java), clicks
on a place and looks at three things: the frame counter of the map's surface in
SurfaceFlinger, the picture, and the view tree.
"""
import re
import sys
import time

import numpy as np

sys.path.insert(0, ".")
import zoomtest as z

PLACE = (936, 484)                 # the label of Cuba in the first view of a freshly started Maps (1280x800 VM)
CLOSE = (804, 426)                 # the X of the place card
PINCH = "CLASSPATH=/data/local/tmp/pinch.dex app_process / Pinch %d %d 16 %d %s h %s"
IN, OUT = "2 96 96 108 117", "2 117 117 104 96"
MAPS = "com.google.android.apps.maps"


def frames():
    """Frame counters of the map's surface and of the app's window."""
    out = z.sh("dumpsys SurfaceFlinger 2>/dev/null | grep -E -A1 'Layer \\[[0-9]+\\] .*(SurfaceView\\[%s.*BLAST|VRI-%s)'" % (MAPS, MAPS))
    sv = re.search(r"SurfaceView\[.*?\n.*?frame=(\d+)", out)
    vri = re.search(r"VRI-.*?\n.*?frame=(\d+)", out)
    return (int(sv.group(1)) if sv else -1, int(vri.group(1)) if vri else -1)


def texts():
    x = z.sh("su 0 uiautomator dump /data/local/tmp/ui.xml >/dev/null 2>&1; su 0 cat /data/local/tmp/ui.xml")
    return re.findall(r'text="([^"]{2,30})"', x)[:6]


def picture():
    a = np.asarray(z.shot()).astype(int)
    black = (a[140:380, 850:1195].sum(axis=2) < 30).mean() > 0.5
    card = (a[415:435, 560:640].sum(axis=2) > 720).mean() > 0.9
    return bool(black), bool(card)


def fresh():
    """Maps and the launcher started again; waits for the first view."""
    z.sh(f"am force-stop --user 10 {MAPS}; am force-stop --user 10 com.android.car.carlauncher")
    for _ in range(30):
        time.sleep(2)
        if z.sh(f"pidof {MAPS}") and "Search here" in texts():
            time.sleep(4)
            black, card = picture()
            if not black and not card:
                return True
    return False


def trial(end, rest, delay):
    """Pinch at the place, ended in the given way; click on the place `delay` s later.
    Returns a short verdict: ok, or what was wrong."""
    wrong = []
    f0 = frames()
    extra = max(0.0, delay - 0.05)
    z.sh(PINCH % (PLACE + (rest, end, IN)) + (f"; sleep {extra:.2f}" if extra else "")
         + f"; input mouse tap {PLACE[0]} {PLACE[1]}")
    time.sleep(3)
    f1 = frames()
    black, card = picture()
    t = texts()
    if black:
        wrong.append("black")
    if f1[0] - f0[0] < 5:
        wrong.append(f"map drew {f1[0] - f0[0]} frames")
    if "Cuba" not in t[:1]:
        wrong.append("place not selected")
    elif not card:
        wrong.append("card not on the screen")
    # close the card, undo the zoom the ordinary way: is the map still drawing?
    z.sh(f"input mouse tap {CLOSE[0]} {CLOSE[1]}")
    time.sleep(2.5)
    black2, card2 = picture()
    t2 = texts()
    if "Cuba" in t2[:1]:
        wrong.append("card did not close")
    elif card2:
        wrong.append("closed card still on the screen")
    f2 = frames()
    z.sh(PINCH % (PLACE + (150, "up", OUT)))
    time.sleep(1.5)
    f3 = frames()
    if f3[0] - f2[0] < 3:
        wrong.append(f"map drew {f3[0] - f2[0]} frames for the next pinch")
    if picture()[0]:
        wrong.append("black after the next pinch")
    return wrong


def series(end, rest, delays, repeats):
    for d in delays:
        bad = []
        for i in range(repeats):
            w = trial(end, rest, d)
            if w:
                bad.append("; ".join(w))
                if not fresh():
                    print("   Maps did not come back"); return
        print(f"end={end:9s} rest {rest:3d} ms, click {d:4.2f} s after: wrong {len(bad)}/{repeats}"
              + ("   [" + " | ".join(bad) + "]" if bad else ""), flush=True)


if __name__ == "__main__":
    z.sh("su 0 setprop debug.wheel_zoom.packages ''")
    print("fresh start:", fresh(), "frames", frames(), texts()[:2], flush=True)
    reps = int(sys.argv[1])
    for spec in sys.argv[2:]:
        end, rest, delays = spec.split(":")
        series(end, int(rest), [float(v) for v in delays.split(",")], reps)
