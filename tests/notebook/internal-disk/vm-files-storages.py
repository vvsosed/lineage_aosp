#!/usr/bin/env python3
"""Drives the Files app in a test VM over the two new storages: "Android system" and the
internal hard disk (in the VM a stand-in disk file with NTFS on the second SATA port).

    vm-files-storages.py OUTPUT_DIRECTORY          (the VM is localhost:5555)

For a VM only: it taps, and it makes a folder "FromFiles" in /data/local/tmp and in the
top folder of the hard disk (and removes both again, as root). The helpers are those of
../files/vm-filestest.py.
"""
import importlib.util
import os
import sys
import time

spec = importlib.util.spec_from_file_location(
    "filestest", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "files", "vm-filestest.py"))
ft = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ft)
sh, nodes, find, tap, tap_text, shot, check, bad = (
    ft.sh, ft.nodes, ft.find, ft.tap, ft.tap_text, ft.shot, ft.check, ft.bad)
ROOTS = "content://com.android.externalstorage.documents/root/"


def titles(right_of=250):
    return [n[0] for n in nodes() if n[2] == "title" and n[3][0] > right_of]


def side():
    return [n[0] for n in nodes() if n[2] == "title" and n[3][0] < 250]


def show(root):
    sh("am start --user 10 -a android.intent.action.VIEW -t vnd.android.document/root "
       f"-d {ROOTS}{root}")
    time.sleep(5)


def new_folder(name):
    more = next((n for n in nodes() if n[1] == "More options"), None)
    if not more:
        return bad("no menu button on the screen")
    tap(more)
    time.sleep(2)
    item = find("New folder", "title", tries=2)
    if not item:
        sh("input keyevent KEYCODE_BACK")
        return False
    tap(item)
    time.sleep(2)
    sh(f"input text {name}")
    time.sleep(1)
    okay = find("OK", "button1") or find("Ok", "button1")
    if not okay:
        sh("input keyevent KEYCODE_BACK; input keyevent KEYCODE_BACK")
        return bad("New folder dialog without an OK button")
    tap(okay)
    time.sleep(3)
    return True


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    ft.out = sys.argv[1]
    os.makedirs(ft.out, exist_ok=True)
    before = ft.crashes()
    print("build:  " + sh("getprop ro.build.date").strip())
    sh("input keyevent KEYCODE_WAKEUP; input keyevent KEYCODE_HOME")
    sh(f"am force-stop --user 10 {ft.FILES}")
    sh("su 0 rm -rf /data/local/tmp/FromFiles")
    time.sleep(2)

    # 1. Android's own directories
    show("android-system")
    check(ft.top().startswith(ft.FILES), "Files opens the storage Android system", ft.top())
    shot("android-system-top")
    listed = titles()
    check({"data", "system", "vendor", "product"} <= set(listed),
          "its top folder lists Android's directories", ", ".join(listed))
    check(not ({"proc", "sys", "dev", "bin", "etc", "sdcard"} & set(listed)),
          "no proc, sys, dev and no symbolic links there")
    names = side()
    print("        side list: " + ", ".join(names))
    check("Android system" in names, '"Android system" is in the side list')
    ft.readable("android-system-readable", "data", "title", "Files, a folder of Android system")
    if tap_text("data", "title") and tap_text("local", "title") and tap_text("tmp", "title"):
        inside = titles()
        check("marker-internal-disk.txt" in inside, "data/local/tmp shows its files", ", ".join(inside[:8]))
        if new_folder("FromFiles"):
            real = sh("su 0 ls -ldZ /data/local/tmp/FromFiles").strip()
            check("shell shell" in real and "shell_data_file" in real,
                  "New folder in data/local/tmp: made, with the owner and label of that folder", real)
            check("FromFiles" in titles(), "the new folder shows in Files")
        else:
            bad('no "New folder" in the menu of data/local/tmp')
        shot("android-system-tmp")
    show("android-system")
    if tap_text("system", "title"):
        check("bin" in titles() or "etc" in titles(), "system lists its folders", ", ".join(titles()[:10]))
        made = new_folder("FromFiles")
        gone = "No such file" in sh("su 0 ls -d /system/FromFiles 2>&1")
        check(gone, "nothing can be made in system (read-only)",
              "New folder offered" if made else "New folder not offered")
        shot("android-system-system")

    # 2. the hard disk
    disk = [l for l in sh("sm list-volumes public").splitlines() if " mounted " in l]
    if not disk:
        bad("no public volume is mounted (the stand-in hard disk)")
    else:
        uuid = disk[0].split()[-1]
        sh(f"su 0 rm -rf /mnt/media_rw/{uuid}/FromFiles")
        show(uuid)
        listed = titles()
        shot("hard-disk-top")
        names = side()
        print(f"        hard disk {uuid}; side list: " + ", ".join(names))
        check({"Docs", "Films"} <= set(listed), "Files lists the hard disk's folders", ", ".join(listed))
        if new_folder("FromFiles"):
            real = sh(f"su 0 ls -ld /mnt/media_rw/{uuid}/FromFiles").strip()
            check("FromFiles" in real and "No such" not in real, "New folder on the hard disk", real)
        else:
            bad('no "New folder" in the menu of the hard disk')
        if tap_text("Docs", "title"):
            check("note.txt" in titles(), "a file on the hard disk is listed", ", ".join(titles()))
        sh(f"su 0 rm -rf /mnt/media_rw/{uuid}/FromFiles")
    sh("su 0 rm -rf /data/local/tmp/FromFiles")
    sh("input keyevent KEYCODE_HOME")
    check(ft.crashes() == before, "no crash of Files or of the storage provider")
    print("RESULT: " + ("FAILED: " + "; ".join(ft.failed) if ft.failed else "Files works on both storages"))
    sys.exit(1 if ft.failed else 0)


if __name__ == "__main__":
    main()
