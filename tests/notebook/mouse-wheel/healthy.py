"""The wheel zoom of the framework (property on) followed by a click or a dropped pin, each
time in a Google Maps whose renderer is healthy (in the VM the first photo card of a place
kills the host renderer's context of the app: see qemu.out)."""
import os, sys, time
sys.path.insert(0, ".")
sys.path.insert(0, os.path.join(os.path.dirname(os.path.realpath(__file__)), "../../../scripts"))
from env_settings import setting  # noqa: E402
import stucktest as s
import realtest as r
z = s.z
Q = os.path.join(setting("AOSP_WORK"), "vm-wheel/qemu.out")
errs = lambda: open(Q, errors="replace").read().count("Illegal command buffer")
ON = "su 0 setprop debug.wheel_zoom.packages com.google.android.apps.maps"

def click_place(m, notches, delay):
    """Fresh Maps; wheel at the place's label; click on it `delay` s after the last notch."""
    if not s.fresh():
        return "Maps did not start"
    r.goto(m, *s.PLACE)
    n0, f0, e0 = r.cancels(), s.frames(), errs()
    m.wheel(notches, gap=delay)
    m.click()
    time.sleep(3.5)
    black, card = s.picture(); t = s.texts()[:1]; f1 = s.frames()
    return (f"black {black}, card on the screen {card}, in the view tree {t == ['Cuba']}, map frames +{f1[0] - f0[0]}, "
            f"pinches ended by the handler's own frame {r.cancels() - n0}, renderer errors +{errs() - e0}")

def pins(m, n):
    """One healthy Maps, no photo card: wheel, then a long press that drops a pin."""
    if not s.fresh():
        print("Maps did not start"); return
    bad = 0
    spots = [(1120, 330), (1000, 250), (1180, 420), (950, 330)]
    for i in range(n):
        x, y = spots[i % len(spots)]
        r.goto(m, x, y)
        f0, e0 = s.frames(), errs()
        m.wheel(1 if i % 2 == 0 else -1, gap=0.12)
        z.sh(f"input touchscreen swipe {x} {y} {x} {y} 1300")
        time.sleep(3)
        black, card = s.picture(); t = s.texts()[:1]; f1 = s.frames()
        ok = (not black) and card and t == ["Dropped pin"] and f1[0] - f0[0] >= 5 and errs() == e0
        # close the card with the mouse: picture and view tree must agree again
        p = r.find("Close")
        if p:
            r.goto(m, *p); m.click(); time.sleep(2.5)
        black2, card2 = s.picture(); t2 = s.texts()[:1]
        ok = ok and not black2 and not card2 and t2 != ["Dropped pin"]
        bad += not ok
        print(f"  pin {i + 1}: black {black}, card {card}/{t}, map frames +{f1[0] - f0[0]}, errors +{errs() - e0}; "
              f"after closing: black {black2}, card {card2}/{t2}", flush=True)
    print(f"wheel, then a dropped pin: wrong {bad}/{n}", flush=True)

if __name__ == "__main__":
    z.sh(ON)
    m = r.vmmouse.Mouse()
    try:
        if sys.argv[1] == "click":
            for d in (0.08, 0.3, 1.0):
                for i in range(int(sys.argv[2])):
                    print(f"1 notch, click on the place {d:4.2f} s later: {click_place(m, 1, d)}", flush=True)
        elif sys.argv[1] == "pins":
            pins(m, int(sys.argv[2]))
    finally:
        m.close()
