import os, sys, time
sys.path.insert(0, ".")
sys.path.insert(0, os.path.join(os.path.dirname(os.path.realpath(__file__)), "../../../scripts"))
from env_settings import setting  # noqa: E402
import stucktest as s
import realtest as r
z = s.z
D = os.path.join(setting("AOSP_WORK"), "logs/mouse-wheel-2026-11-18/vm/")
Q = os.path.join(setting("AOSP_WORK"), "vm-wheel/qemu.out")
errs = lambda: open(Q, errors="replace").read().count("Illegal command buffer")
COAST = (935, 470)
prop = lambda k, v: z.sh(f"su 0 setprop debug.wheel_zoom.{k} '{v}'")
prop("packages", "com.google.android.apps.maps"); prop("step", "")
e0 = errs()
print("fresh:", s.fresh(), flush=True)
m = r.vmmouse.Mouse()
try:
    print("pointer", r.goto(m, *COAST))
    up = lambda n=1, gap=0.1: (lambda: m.wheel(n, gap=gap))
    r.measure("1 notch up", up(1), 0.5, COAST)
    r.measure("1 notch down", up(-1), -0.5, COAST)
    prop("packages", "")
    r.measure("list empty: 2 notches up", up(2), 0.0, COAST)
    prop("packages", "org.example.other, com.google.android.apps.maps")
    r.measure("two names in the list: 1 notch up", up(1), 0.5, COAST)
    r.measure("two names in the list: 1 notch down", up(-1), -0.5, COAST)
    prop("packages", "com.google.android.apps.maps"); prop("step", "100")
    r.measure("step 100: 1 notch up", up(1), 1.0, COAST)
    r.measure("step 100: 1 notch down", up(-1), -1.0, COAST)
    prop("step", "25")
    r.measure("step 25: 2 notches up", up(2), 0.5, COAST)
    r.measure("step 25: 2 notches down", up(-2), -0.5, COAST)
    prop("step", "")
    # the pointer moves between two notches: two pinches, the second about the new place
    def moved():
        m.wheel(1, gap=0.05); m.move(120, 0); time.sleep(0.05); m.wheel(-1, gap=0.1)
    n0 = r.cancels(); moved(); time.sleep(1.5)
    print(f"1 up, pointer 120 px right, 1 down: pinches ended {r.cancels() - n0}, pointer {r.pointer(m)}", flush=True)
    # a click on open water in the middle of a zoom, then the wheel again
    r.goto(m, 1100, 300)
    t0 = s.texts()[:2]; n0 = r.cancels()
    m.wheel(1, gap=0.06); m.click(); time.sleep(2)
    print(f"1 notch, click on open water 60 ms later: view tree {t0} -> {s.texts()[:2]}, black {s.picture()[0]}, "
          f"pinches ended by the handler's own frame {r.cancels() - n0}", flush=True)
    r.measure("then 1 notch down at the same place", up(-1), -0.5, (1100, 300))
    r.measure("3 notches up", up(3), 1.5, (1100, 300))
    r.measure("3 notches down", up(-3), -1.5, (1100, 300))
    z.shot(D + "w8-after-side-cases.png")
    print("renderer errors during all of it: +%d" % (errs() - e0))
    print("Maps pid", z.sh("pidof com.google.android.apps.maps"), "| crash lines:",
          z.sh("logcat -d | grep -E 'FATAL EXCEPTION|ANR in |am_anr|am_crash' | grep -v adbd | wc -l"))
finally:
    m.close()
