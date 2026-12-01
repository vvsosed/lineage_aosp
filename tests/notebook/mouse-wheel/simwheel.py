"""The finger distances, frame by frame, that the planned handler produces for a number of wheel
notches arriving at once: tokens for the Pinch tool ("x" = cancel and fingers down again)."""
import math

NEAR, FAR, DOWN = 96.0, 384.0, 2.0
EASE, MIN_LEVELS, MAX_LEVELS = 0.35, 0.04, 0.5


def tokens(notches, levels_per_notch=0.5):
    pending = notches * levels_per_notch
    out = []
    phase = "none"
    span = 0.0
    for _ in range(2000):
        if phase == "none":
            if pending == 0:
                break
            if out:
                out.append("x")
            span = DOWN
            out.append(span)
            phase = "down"
        elif phase == "down":
            span = FAR if pending < 0 else NEAR
            out.append(span)
            phase = "placed"
        elif phase == "placed":
            out.append(span)
            phase = "pinch"
        else:
            if pending == 0:
                break
            levels = pending * EASE
            mag = min(abs(pending), max(MIN_LEVELS, min(MAX_LEVELS, abs(levels))))
            levels = math.copysign(mag, pending)
            new = span * 2.0 ** levels
            regrip = False
            if new > FAR or new < NEAR:
                new = min(FAR, max(NEAR, new))
                levels = math.log2(new / span)
                regrip = True
            if new != span:
                span = new
                pending -= levels
                if abs(pending) < 0.001:
                    pending = 0
                out.append(span)
            if regrip:
                phase = "none"
    return " ".join(t if isinstance(t, str) else f"{t:.2f}" for t in out)


if __name__ == "__main__":
    import sys
    for n in sys.argv[1:]:
        t = tokens(float(n))
        print(n, "notches:", len(t.split()), "events:", t)
