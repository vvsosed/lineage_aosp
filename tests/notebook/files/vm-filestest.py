#!/usr/bin/env python3
"""Drives the Files app in a test VM and checks what a user would do with it.

    vm-filestest.py OUTPUT_DIRECTORY [--camera]        (the VM is localhost:5555)

For the VM only: it taps, opens files and presses Back. It needs a photo and a video
under DCIM/Camera and a recording under Recordings/Sound records (the camera test and a
recording made earlier leave them there), and the Python module PIL on the PC.

What it checks, each with a line "ok" or "FAILED":
  - "Files" and "Gallery" are in the list of all apps, and the tap on "Files" opens it;
  - the app's text can be read: contrast of a line of the side list against its
    background, by the usual formula (4.5 is the least for ordinary text; white on white
    is 1), in the app and in the "pick a file" dialog that other apps use (which has
    no side list: its heading is measured), and for a name typed into the "New folder"
    dialog, whose colours come from another place than the pages' (nothing is created:
    the dialog is cancelled);
  - the storage's folders are listed; a photo and a video open in the gallery, a
    recording in the music player's small window; Back returns to the list each time;
  - "open the storage", "open a folder" and "show downloads", asked the way another app
    asks, open the Files app without a question which app to use;
  - with --camera (a camera attached, vcam.py): the camera app's button for the last
    picture opens the gallery;
  - the app's own night mode: it prints what the system has stored and what the system's
    record of the Files activity says, at the first start of the run and at a later one
    (at a first start ever "not stored" and "day" are expected, and the pages are dark
    all the same; later "stored" and "night" are required);
  - none of the apps involved crashed.
"""
import os
import re
import subprocess
import sys
import time

from PIL import Image

DEV = "localhost:5555"
FILES = "com.android.car.documentsui"
GALLERY = "org.lineageos.glimpse"
failed = []


def adb(*args, binary=False, timeout=60):
    out = subprocess.run(["adb", "-s", DEV, *args], stdin=subprocess.DEVNULL,
                         capture_output=True, timeout=timeout).stdout
    return out if binary else out.decode(errors="replace").replace("\r", "")


def sh(cmd, **kw):
    return adb("shell", cmd, **kw)


def ok(what):
    print("ok      " + what)


def bad(what):
    print("FAILED  " + what)
    failed.append(what)


def check(cond, what, detail=""):
    (ok if cond else bad)(what + (f" ({detail})" if detail else ""))
    return cond


def top():
    m = re.search(r"topResumedActivity=\S+ u10 (\S+)", sh("dumpsys activity activities"))
    return m.group(1) if m else ""


def shot(name):
    path = os.path.join(out, name + ".png")
    with open(path, "wb") as f:
        f.write(adb("exec-out", "screencap", "-p", binary=True))
    return path


def nodes():
    """Texts on the screen: (text, description, resource id, (l, t, r, b))."""
    xml = sh("su 0 rm -f /data/local/tmp/ui.xml; "
             "su 0 uiautomator dump /data/local/tmp/ui.xml >/dev/null 2>&1; "
             "su 0 cat /data/local/tmp/ui.xml 2>/dev/null")
    found = []
    for m in re.finditer(r"<node ([^>]*)/?>", xml):
        at = dict(re.findall(r'([a-z-]+)="([^"]*)"', m.group(1)))
        b = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", at.get("bounds", ""))
        if b and (at.get("text") or at.get("content-desc")):
            found.append((at.get("text", ""), at.get("content-desc", ""),
                          at.get("resource-id", "").split("/")[-1],
                          tuple(int(v) for v in b.groups())))
    return found


def find(text, rid=None, tries=5):
    """The node with this text (and resource id), waiting a little for it."""
    for _ in range(tries):
        for n in nodes():
            if (n[0] == text or (text.endswith("*") and n[0].startswith(text[:-1]))) \
                    and (rid is None or n[2] == rid):
                return n
        time.sleep(1.5)
    return None


def tap(node, dy=0):
    l, t, r, b = node[3]
    sh(f"input tap {(l + r) // 2} {(t + b) // 2 + dy}")


def tap_text(text, rid=None, dy=0, wait=3):
    n = find(text, rid)
    if not n:
        bad(f'"{text}" is not on the screen')
        return False
    tap(n, dy)
    time.sleep(wait)
    return True


def luminance(c):
    def lin(v):
        v /= 255
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * lin(c[0]) + 0.7152 * lin(c[1]) + 0.0722 * lin(c[2])


def contrast(png, box):
    """Contrast of the text in the box: its commonest colour is the background, the
    colour farthest from it in brightness is the text."""
    im = Image.open(png).convert("RGB").crop(box)
    colours = im.getcolors(im.size[0] * im.size[1])
    back = max(colours)[1]
    lb = luminance(back)
    text = max((c for _, c in colours), key=lambda c: abs(luminance(c) - lb))
    hi, lo = max(lb, luminance(text)), min(lb, luminance(text))
    return (hi + 0.05) / (lo + 0.05), back, text


def readable(name, text, rid, what):
    n = find(text, rid)
    if not n:
        return bad(f'{what}: "{text}" is not on the screen')
    ratio, back, col = contrast(shot(name), n[3])
    check(ratio >= 4.5, f"{what}: text can be read",
          "contrast %.1f, text #%02x%02x%02x on #%02x%02x%02x" % (ratio, *col, *back))


def typed_text_readable(name):
    """Menu, New folder, type a name, measure it inside the field, Cancel."""
    more = next((n for n in nodes() if n[1] == "More options"), None)
    if not more:
        return bad("New folder dialog: no menu button on the screen")
    tap(more)
    time.sleep(2)
    if not tap_text("New folder", "title"):
        return
    sh("input text Proba")
    time.sleep(2)
    field = find("Proba", "text1")
    if not field:
        sh("input keyevent KEYCODE_BACK; input keyevent KEYCODE_BACK")
        return bad("New folder dialog: the typed name is not in its field")
    l, t, r, b = field[3]
    ratio, back, col = contrast(shot(name), (l + 8, t + 14, r - 8, b - 6))   # inside the frame
    check(ratio >= 4.5, "New folder dialog: the typed name can be read",
          "contrast %.1f, text #%02x%02x%02x on #%02x%02x%02x" % (ratio, *col, *back))
    cancel = find("CANCEL", "button2") or find("Cancel", "button2")
    if cancel:
        tap(cancel)
    else:
        sh("input keyevent KEYCODE_BACK; input keyevent KEYCODE_BACK")
    time.sleep(2)


def night_state(what):
    """What the system has stored and what it thinks of the Files activity on top."""
    stored = "com.android.car.documentsui_config.xml" in sh(
        "su 0 ls /data/system_ce/10/package_configs/ 2>/dev/null")
    act = sh("dumpsys activity activities")
    m = re.search(r"\* Hist\s+#\d+: ActivityRecord\{\S+ u10 %s/\S+FilesActivity.*?CurrentConfiguration=\{([^}]*)"
                  % re.escape(FILES), act, flags=re.S)
    system_says = "?" if not m else ("night" if " night " in m.group(1) else "day")
    print(f"        {what}: the app's own night mode is {'stored' if stored else 'not stored'} "
          f"in the system; the system's record of the Files activity says {system_says}")
    return stored, system_says


def crashes():
    log = sh("logcat -d -b crash")
    return len(re.findall(r"Process: (?:%s|%s|com\.android\.music|org\.lineageos\.aperture|"
                          r"com\.android\.providers\.media\S*|com\.android\.externalstorage)\b"
                          % (re.escape(FILES), re.escape(GALLERY)), log))


def last_start():
    lines = [l for l in sh("logcat -d -b system").splitlines() if "ActivityTaskManager: START u10" in l]
    return lines[-1] if lines else ""


def open_and_back(title_prefix, expect, what, wait=6):
    """Tap the file whose name starts so; say which app came up; go back."""
    n = find(title_prefix + "*", "title")
    if not n:
        return bad(f"{what}: no file {title_prefix}... in the list")
    sh("logcat -c")
    tap(n, dy=-60)                      # the picture above the name
    time.sleep(wait)
    t = top()
    shot(what.replace(" ", "-"))
    m = re.search(r"typ=(\S+)", last_start())
    check(t.startswith(expect), f"{what} opens in {expect}", f"{t}, type {m.group(1) if m else '?'}")
    sh("input keyevent KEYCODE_BACK")
    time.sleep(2)
    if not top().startswith(FILES):     # the video player hides its bars at the first Back
        sh("input keyevent KEYCODE_BACK")
        time.sleep(2)
    check(top().startswith(FILES), f"Back after {what} returns to Files", top())


def asked(what, args, expect):
    sh("am force-stop --user 10 " + FILES)
    time.sleep(1)
    sh(f"am start --user 10 {args}")
    time.sleep(5)
    t = top()
    check(t.startswith(expect), f"{what} opens {expect.split('/')[-1]} with no question", t)
    return t


def main():
    global out
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(args) != 1:
        sys.exit(__doc__)
    out = args[0]
    os.makedirs(out, exist_ok=True)
    before = crashes()
    print("build:  " + sh("getprop ro.build.date").strip()
          + "; night mode: " + sh("cmd uimode night").strip().split(": ")[-1])
    sh("input keyevent KEYCODE_WAKEUP; input keyevent KEYCODE_HOME")
    sh(f"am force-stop --user 10 {FILES}; am force-stop --user 10 {GALLERY}")
    time.sleep(2)

    # 1. the list of all apps
    sh("am start --user 10 -a com.android.car.carlauncher.ACTION_APP_GRID -f 0x24000000")
    time.sleep(4)
    shot("app-list")
    names = [n[0] for n in nodes()]
    check("Files" in names, '"Files" is in the list of all apps')
    if "Gallery" not in names:          # one page further down
        sh("input touchscreen swipe 640 650 640 400 150")
        time.sleep(2)
        names += [n[0] for n in nodes()]
        sh("input touchscreen swipe 640 300 640 660 220")
        time.sleep(2)
    check("Gallery" in names, '"Gallery" is in the list of all apps')
    if tap_text("Files", dy=-40, wait=5):
        check(top().startswith(FILES), "a tap on Files opens the app", top())

    # 2. can it be read
    night_state("first start of this run")
    readable("files-first-screen", "Images", "title", "Files, side list")
    readable("files-first-screen-2", "Downloads", "breadcrumb_text", "Files, path line")

    # 3. browse the storage and open one file of each kind
    # The internal storage carries the device's name. It was "the last entry of the side
    # list" until USB sticks were mounted (2026-11-19): a plugged-in stick comes after it.
    side = [n for n in nodes() if n[2] == "title" and n[3][0] < 250]
    device_name = sh("settings get global device_name").strip()
    storage = next((n for n in side if n[0] == device_name), side[-1])
    print(f'        the storage is called "{storage[0]}" in the side list')
    others = [n[0] for n in side[side.index(storage) + 1:]]
    if others:
        print("        USB disks in the side list: " + ", ".join(others))
    tap(storage)
    time.sleep(4)
    folders = [n[0] for n in nodes() if n[2] == "title" and n[3][0] > 250]
    check({"DCIM", "Download", "Recordings", "Pictures", "Movies"} <= set(folders),
          "the storage's folders are listed", ", ".join(folders))
    shot("files-storage")
    typed_text_readable("new-folder-dialog")
    if tap_text("DCIM", "title") and tap_text("Camera", "title"):
        files = [n[0] for n in nodes() if n[2] == "title" and n[3][0] > 250]
        print("        DCIM/Camera: " + ", ".join(files))
        jpg = next((f for f in files if f.endswith(".jpg")), None)
        mp4 = next((f for f in files if f.endswith(".mp4")), None)
        if jpg:
            open_and_back(jpg[:19], GALLERY, "a photo")
        else:
            bad("no photo in DCIM/Camera")
        if mp4:
            open_and_back(mp4[:19], GALLERY, "a video", wait=8)
        else:
            bad("no video in DCIM/Camera")
    tap(storage)
    time.sleep(3)
    if tap_text("Recordings", "title") and tap_text("Sound records", "title"):
        open_and_back("Sound record", "com.android.music/.AudioPreview", "a recording")

    # 4. the same app, asked by other apps
    asked("open the storage", "-a android.intent.action.VIEW -t vnd.android.document/root "
          "-d content://com.android.externalstorage.documents/root/primary", FILES)
    asked("open a folder", "-a android.intent.action.VIEW -t vnd.android.document/directory "
          "-d content://com.android.externalstorage.documents/document/primary%3ADCIM", FILES)
    asked("show downloads", "-a android.intent.action.VIEW_DOWNLOADS", FILES)
    t = asked("pick a file", "-a android.intent.action.OPEN_DOCUMENT -t '*/*' "
              "-c android.intent.category.OPENABLE", FILES)
    if t.startswith(FILES):
        readable("pick-a-file", "Recent files", "header_title", '"pick a file" dialog')
    sh("input keyevent KEYCODE_BACK")
    time.sleep(1)

    # 5. the camera's button for the last picture
    if "--camera" in sys.argv:
        sh("am force-stop --user 10 org.lineageos.aperture; "
           "am start --user 10 -n org.lineageos.aperture/.CameraActivity")
        time.sleep(9)
        sh("logcat -c; input tap 62 587")
        time.sleep(6)
        shot("camera-last-picture")
        m = re.search(r"act=(\S+)", last_start())
        check(top().startswith(GALLERY), "the camera's button for the last picture opens the gallery",
              f"{top()}, {m.group(1) if m else '?'}")
        sh("input keyevent KEYCODE_BACK")
        time.sleep(2)
        sh("am force-stop --user 10 org.lineageos.aperture")

    sh(f"am force-stop --user 10 {FILES}")
    time.sleep(1)
    sh("am start --user 10 -a android.intent.action.VIEW -t vnd.android.document/root "
       "-d content://com.android.externalstorage.documents/root/primary")
    time.sleep(5)
    stored, system_says = night_state("a later start")
    check(stored and system_says == "night",
          "at a later start the system itself runs the app in night mode")
    sh("input keyevent KEYCODE_HOME")
    after = crashes()
    check(after == before, "no crash of Files, the gallery, the music player or the media index",
          f"{after - before} new" if after != before else "")
    if after != before:
        print("\n".join(l[:200] for l in sh("logcat -d -b crash").splitlines()
                        if "Process:" in l or "Exception" in l)[-1200:])
    print("RESULT: " + ("failed: " + "; ".join(failed) if failed else "all right"))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
