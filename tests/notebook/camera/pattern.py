#!/usr/bin/env python3
"""Does a picture show the test pattern of vcam.py?

    pattern.py FILE [LEFT TOP RIGHT BOTTOM]

Looks at the top fifth of the picture (or of the given rectangle, in pixels: for a
screenshot, the part of the screen that shows the camera) and compares eight columns with
the eight colour bars: white, yellow, cyan, green, magenta, red, blue, near-black. Says
"pattern", "pattern, mirrored" or "no pattern", with the colour found in each column.
Exit code 0 only for "pattern". Needs the Python module PIL.
"""
import sys

from PIL import Image

BARS = [(255, 255, 255), (255, 255, 0), (0, 255, 255), (0, 255, 0),
        (255, 0, 255), (255, 0, 0), (0, 0, 255), (16, 16, 16)]
TOLERANCE = 70          # per colour channel: JPEG, a second JPEG and the screen's scaling


def columns(image):
    """Mean colour of a patch in the middle of each eighth, in the top fifth."""
    w, h = image.size
    found = []
    for i in range(8):
        cx = int((i + 0.5) * w / 8)
        box = (cx - max(1, w // 64), int(h * 0.06), cx + max(1, w // 64), int(h * 0.16))
        patch = image.crop(box).resize((1, 1), Image.BOX)
        found.append(patch.getpixel((0, 0))[:3])
    return found


def matches(found, bars):
    return all(max(abs(a - b) for a, b in zip(colour, bar)) <= TOLERANCE
               for colour, bar in zip(found, bars))


def main():
    if len(sys.argv) not in (2, 6):
        sys.exit(__doc__)
    image = Image.open(sys.argv[1]).convert("RGB")
    if len(sys.argv) == 6:
        image = image.crop(tuple(int(v) for v in sys.argv[2:6]))
    found = columns(image)
    print(f"{sys.argv[1]}: {image.size[0]}x{image.size[1]}, columns: "
          + " ".join("%02x%02x%02x" % c for c in found))
    if matches(found, BARS):
        print("pattern")
        return 0
    if matches(found, BARS[::-1]):
        print("pattern, mirrored")
        return 1
    print("no pattern")
    return 1


if __name__ == "__main__":
    sys.exit(main())
