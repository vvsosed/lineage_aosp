#!/usr/bin/env python3
"""Does a compiled car alert dialog layout keep the custom panel visible below the message?

  dialoglayout.py AAPT2 APK [FILE]     FILE: res/layout-car-v8/car_alert_dialog.xml

AOSP's car overlay (CarFrameworkResVisualRRO, layout-car) puts the message panel
(contentPanel) and the custom panel (customPanel) in a RelativeLayout, both layout_below the
title, at the same place: the "Always allow from this computer" checkbox of the USB debugging
dialog was drawn over the key's fingerprint. Reads the compiled layout with `aapt2 dump xmltree`,
finds the element with android:id/message and the one with android:id/custom (public ids), and
checks, where the two branches meet:
  - order: in a vertical LinearLayout the message's branch comes first; in a RelativeLayout the
    custom branch is layout_below the message's;
  - the custom panel (the parent of android:id/custom) is a child of a LinearLayout:
    AlertController casts its layout parameters to LinearLayout's when the dialog also has a list;
  - in a LinearLayout, the message's branch has a layout_weight and the custom branch none, so a
    long message shrinks and scrolls and the custom panel stays on the screen (or a ScrollView
    holds both, as in AOSP's portrait layout).
One line per check; exit code: the number of failed checks.
"""
import re
import subprocess
import sys

CUSTOM = "0x0102002b"   # android:id/custom
MESSAGE = "0x0102000b"  # android:id/message
ATTR = re.compile(r"\s*A: \S*android:(id|layout_below|orientation|layout_weight)\(0x[0-9a-f]+\)=@?(\S+)")


def tree(aapt2, apk, path):
    out = subprocess.run([aapt2, "dump", "xmltree", "--file", path, apk], capture_output=True,
                         text=True, check=True).stdout
    root = {"name": "", "attrs": {}, "kids": [], "parent": None}
    stack = [(-1, root)]
    for line in out.splitlines():
        indent = len(line) - len(line.lstrip())
        m = re.match(r"\s*E: (\S+)", line)
        if m:
            while stack[-1][0] >= indent:
                stack.pop()
            node = {"name": m.group(1), "attrs": {}, "kids": [], "parent": stack[-1][1]}
            stack[-1][1]["kids"].append(node)
            stack.append((indent, node))
            continue
        m = ATTR.match(line)
        if m:
            stack[-1][1]["attrs"][m.group(1)] = m.group(2)
    return root


def find(n, rid):
    if n["attrs"].get("id") == rid:
        return n
    for k in n["kids"]:
        f = find(k, rid)
        if f:
            return f
    return None


def path_to(n):
    p = []
    while n is not None:
        p.append(n)
        n = n["parent"]
    return p[::-1]


def weight(n):
    try:
        return float(n["attrs"].get("layout_weight", "0"))
    except ValueError:
        return 0.0


def main():
    if len(sys.argv) not in (3, 4):
        sys.exit(__doc__)
    path = sys.argv[3] if len(sys.argv) == 4 else "res/layout-car-v8/car_alert_dialog.xml"
    root = tree(sys.argv[1], sys.argv[2], path)
    custom, message = find(root, CUSTOM), find(root, MESSAGE)
    if custom is None or message is None:
        print(f"FAIL  {path}: no android:id/custom or android:id/message")
        return 1
    pc, pm = path_to(custom), path_to(message)
    i = 0
    while i < min(len(pc), len(pm)) and pc[i] is pm[i]:
        i += 1
    meet, cb, mb = pc[i - 1], pc[i], pm[i]
    fails = 0

    def check(good, text):
        nonlocal fails
        print(("ok    " if good else "FAIL  ") + text)
        fails += 0 if good else 1

    vertical = meet["name"] == "LinearLayout" and meet["attrs"].get("orientation") == "1"
    if vertical:
        check(meet["kids"].index(mb) < meet["kids"].index(cb),
              "custom panel after the message in a vertical LinearLayout")
    elif meet["name"] == "RelativeLayout":
        below = cb["attrs"].get("layout_below")
        check(below is not None and below == mb["attrs"].get("id"),
              f"custom panel layout_below the message panel (it is below {below}, the message "
              f"panel {mb['attrs'].get('id')} below {mb['attrs'].get('layout_below')})")
    else:
        check(False, f"the two panels meet in a {meet['name']}, not a vertical LinearLayout or "
                     f"a RelativeLayout")
    panel = custom["parent"]
    check(panel["parent"] is not None and panel["parent"]["name"] == "LinearLayout",
          f"custom panel's parent is a LinearLayout (it is a {panel['parent']['name']}: "
          f"AlertController casts to LinearLayout.LayoutParams)")
    if vertical:
        scrolls = any(n["name"] == "ScrollView" for n in path_to(meet))
        check(scrolls or (weight(mb) > 0 and weight(cb) == 0),
              "both panels scroll together (a ScrollView around them)" if scrolls else
              f"the message shrinks first (weights: message {weight(mb):g}, custom {weight(cb):g})")
    return fails


if __name__ == "__main__":
    sys.exit(main())
