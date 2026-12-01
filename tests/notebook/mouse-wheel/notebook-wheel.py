#!/usr/bin/env python3
"""Wheel zoom on the notebook itself: notches written as root into the real mouse's input
device (the path a roll of the wheel takes), the zoom measured from screenshots.

  notebook-wheel.py ADDRESS            # finds the mouse, shows the pointer, measures notches
"""
import math
import re
import subprocess
import sys
import time

sys.path.insert(0, __file__.rsplit("/", 1)[0])
import zoomtest as z

ADDRESS = sys.argv[1] if len(sys.argv) > 1 else "192.168.1.84"
z.SERIAL = ADDRESS + ":5555"
CARD = (680, 110, 1880, 1000)          # the map card on the 1920x1080 screen, inside its edges


def sh(cmd, timeout=60):
    return z.sh(cmd, timeout)


def mouse_device():
    out = sh("su 0 sh -c 'for d in /sys/class/input/event*; do echo \"$d|$(cat $d/device/name)|"
             "$(cat $d/device/capabilities/rel)\"; done'")
    for line in out.splitlines():
        node, name, rel = (line.split("|") + ["", ""])[:3]
        try:
            bits = int(rel.split()[-1], 16)
        except (ValueError, IndexError):
            continue
        if bits & (1 << 8) and bits & 3 == 3:          # REL_WHEEL and REL_X, REL_Y
            return "/dev/input/" + node.rsplit("/", 1)[1], name
    return None, None


def pointer():
    out = sh("dumpsys input")
    q = out[out.find("RecentQueue"):]
    q = q[:q.find("PendingEvent")] if "PendingEvent" in q else q
    pos = None
    for line in q.splitlines():
        if "source=MOUSE" in line or "HOVER" in line:
            m = re.search(r"pointers=\[0: \((-?[0-9.]+), (-?[0-9.]+)\)", line)
            if m:
                pos = (float(m.group(1)), float(m.group(2)))
    return pos


def move(dev, dx, dy):
    """Relative movement in small steps (large ones are accelerated)."""
    cmds = []
    while dx or dy:
        sx = max(-4, min(4, dx))
        sy = max(-4, min(4, dy))
        cmds.append(f"sendevent {dev} 2 0 {sx}; sendevent {dev} 2 1 {sy}; sendevent {dev} 0 0 0")
        dx -= sx
        dy -= sy
    for i in range(0, len(cmds), 40):
        sh("su 0 sh -c '" + "; ".join(cmds[i:i + 40]) + "'")


def goto(dev, x, y):
    move(dev, 3, 3)
    time.sleep(0.4)
    for _ in range(10):
        p = pointer()
        if p is None:
            move(dev, 5, 5)
            time.sleep(0.4)
            continue
        dx, dy = round(x - p[0]), round(y - p[1])
        if abs(dx) <= 2 and abs(dy) <= 2:
            return p
        move(dev, dx, dy)
        time.sleep(0.5)
    return pointer()


def wheel(dev, notches, gap=0.12):
    step = 1 if notches > 0 else -1
    one = f"sendevent {dev} 2 8 {step}; sendevent {dev} 2 11 {120 * step}; sendevent {dev} 0 0 0"
    sh("su 0 sh -c '" + f"; sleep {gap}; ".join([one] * abs(notches)) + "'")


def cancels():
    return int(sh("logcat -b events -d | grep view_enqueue_input_event | grep -c 'Motion - Cancel'") or 0)


def measure(dev, label, notches, centre, save=None):
    a = z.settle()
    n0 = cancels()
    wheel(dev, notches)
    b = z.settle()
    if save:
        b.save(save)
    f, s, same = z.zoom_factor(a, b, centre, region=CARD)
    print(f"{label:28s} expected {notches * 0.5:+.2f} levels, measured {math.log2(f):+.2f} "
          f"(match {s:.2f}, unchanged would match {same:.2f}), pinches ended: {cancels() - n0}", flush=True)


if __name__ == "__main__":
    dev, name = mouse_device()
    print("mouse:", dev, name, "| pointer:", pointer())
