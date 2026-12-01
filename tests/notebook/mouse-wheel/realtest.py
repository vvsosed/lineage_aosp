import math, re, sys, time
sys.path.insert(0, ".")
import zoomtest as z, vmmouse

def pointer(m):
    out = m.sh("dumpsys input")
    q = out[out.find("RecentQueue"):]
    q = q[:q.find("PendingEvent")]
    pos = None
    for line in q.splitlines():
        if "deviceId=7" in line or "Wheel" in line or "source=MOUSE" in line:
            mm = re.search(r"pointers=\[0: \((-?[0-9.]+), (-?[0-9.]+)\)", line)
            if mm and "deviceId=-1" not in line:
                pos = (float(mm.group(1)), float(mm.group(2)))
    return pos

def goto(m, x, y):
    m.move(3, 3); time.sleep(0.3)
    for _ in range(8):
        p = pointer(m)
        if p is None:
            m.move(5, 5); time.sleep(0.3); continue
        dx, dy = round(x - p[0]), round(y - p[1])
        if abs(dx) <= 1 and abs(dy) <= 1:
            return p
        m.move(dx, dy); time.sleep(0.4)
    return pointer(m)

def cancels():
    return int(z.sh("logcat -b events -d | grep view_enqueue_input_event | grep -c 'Motion - Cancel'") or 0)

def measure(label, action, expect, centre):
    a = z.settle(); n0 = cancels()
    action()
    b = z.settle(); n1 = cancels()
    f, s, same = z.zoom_factor(a, b, centre)
    exp = "" if expect is None else f"expected {expect:+.2f} levels, "
    print(f"{label:46s} {exp}measured {math.log2(f):+.2f} (match {s:.2f}, unchanged {same:.2f}), pinches ended: {n1 - n0}", flush=True)
    return a, b

def black_share(img=None):
    import numpy as np
    a = np.asarray(img or z.shot()).astype(int)
    r = a[140:380, 850:1195]
    return 100.0 * (r.sum(axis=2) < 30).mean()

def texts():
    x = z.sh("su 0 uiautomator dump /data/local/tmp/ui.xml >/dev/null 2>&1; su 0 cat /data/local/tmp/ui.xml")
    return re.findall(r'text="([^"]{2,30})"', x)[:6]

def find(text):
    x = z.sh("su 0 uiautomator dump /data/local/tmp/ui.xml >/dev/null 2>&1; su 0 cat /data/local/tmp/ui.xml")
    mm = re.search(r'(?:text|content-desc)="%s"[^>]*?bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"' % re.escape(text), x)
    if not mm:
        return None
    x0, y0, x1, y1 = map(int, mm.groups())
    return (x0 + x1) // 2, (y0 + y1) // 2
