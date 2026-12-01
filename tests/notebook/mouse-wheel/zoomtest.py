#!/usr/bin/env python3
"""Measures how far the map in the VM's (or notebook's) map card zooms between two screenshots.

The map keeps the point under the gesture's centre in place, so the second screenshot is the
first one scaled about that point. The factor is found by comparing the water areas (their
colour does not change with the zoom level) for a range of factors.
"""
import io
import math
import subprocess
import sys
import time

import numpy as np
from PIL import Image

SERIAL = "localhost:5555"
REGION = (850, 90, 1195, 630)          # map area of the 1280x800 VM screen right of the app's panel


def sh(cmd, timeout=60):
    return subprocess.run(["adb", "-s", SERIAL, "shell", cmd], capture_output=True, text=True,
                          timeout=timeout).stdout.strip()


def shot(name=None):
    png = subprocess.run(["adb", "-s", SERIAL, "exec-out", "screencap", "-p"], capture_output=True,
                         timeout=30).stdout
    if name:
        open(name, "wb").write(png)
    return Image.open(io.BytesIO(png)).convert("RGB")


def water(img):
    a = np.asarray(img).astype(np.int16)
    return (a[:, :, 2] - a[:, :, 0]) > 60


def zoom_factor(before, after, centre, region=REGION):
    """Returns (factor, agreement at that factor, agreement at factor 1)."""
    wa, wb = water(before), water(after)
    x0, y0, x1, y1 = region
    ys, xs = np.mgrid[y0:y1, x0:x1]
    cx, cy = centre
    best = (1.0, -1.0)
    same = None

    def score(f):
        sx = np.rint(cx + (xs - cx) / f).astype(np.int32)
        sy = np.rint(cy + (ys - cy) / f).astype(np.int32)
        ok = (sx >= x0) & (sx < x1) & (sy >= y0) & (sy < y1)
        if ok.sum() < 20000:
            return -1.0
        a = wa[sy[ok], sx[ok]]
        b = wb[ys[ok], xs[ok]]
        # agreement, corrected for the share that agrees by chance
        pa, pb = a.mean(), b.mean()
        chance = pa * pb + (1 - pa) * (1 - pb)
        return ((a == b).mean() - chance) / max(1e-6, 1 - chance)

    for lf in np.linspace(-2.5, 2.5, 201):
        f = 2.0 ** lf
        s = score(f)
        if abs(lf) < 1e-9:
            same = s
        if s > best[1]:
            best = (f, s)
    lo = math.log2(best[0])
    for lf in np.linspace(lo - 0.03, lo + 0.03, 31):
        s = score(2.0 ** lf)
        if s > best[1]:
            best = (2.0 ** lf, s)
    return best[0], best[1], same


def settle(prev=None, tries=12):
    """Waits until two screenshots in a row are (nearly) equal; returns the last one."""
    a = prev or shot()
    for _ in range(tries):
        time.sleep(1.2)
        b = shot()
        d = np.abs(np.asarray(a).astype(np.int16) - np.asarray(b).astype(np.int16)).max(axis=2)
        x0, y0, x1, y1 = REGION
        if (d[y0:y1, x0:x1] > 24).mean() < 0.002:
            return b
        a = b
    return a


if __name__ == "__main__":
    cx, cy = 1030, 340
    before = settle()
    for spec in sys.argv[1:]:
        cmd = spec.replace(",", " ")
        if cmd.startswith("wheel"):
            n = int(cmd.split()[1])
            out = sh(f"input mouse scroll {cx} {cy} --axis VSCROLL,{n}; echo sent")
        else:
            if cmd.startswith("@"):                  # "@X,Y ..." sets the centre for this and the next gestures
                at, cmd = cmd[1:].split(" ", 1)
                cx, cy = (int(v) for v in at.split(":"))
            out = sh(f"CLASSPATH=/data/local/tmp/pinch.dex app_process / Pinch {cx} {cy} {cmd}")
        after = settle()
        f, s, same = zoom_factor(before, after, (cx, cy))
        print(f"{spec:42s} {out:14s} zoom x{f:5.2f} ({math.log2(f):+.2f} levels), match {s:.2f} (unchanged would match {same:.2f})")
        before = after
