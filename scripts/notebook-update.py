#!/usr/bin/env python3
"""Install a new build on the running notebook (or a VM) over adb. Runs on the host.

    scripts/notebook-update.py ADDRESS [PACKAGE] [--reboot]

    ADDRESS   the notebook's address (adb over the network, port 5555); "localhost" for a VM
    PACKAGE   the update package. Default: <product>-ota.zip in the build output of the
              product that the device runs, which this builds (in the container):
                  AOSP_DEVICE=tm1709_car BUILD_JOBS=8 scripts/container.sh -d aosp-build \\
                      scripts/build-aosp.sh otapackage
    --reboot  restart into the new build when it is written, and wait until it has booted

The disk has every system partition twice (slots a and b). Android runs from one slot, and
its updater (update_engine) writes the new build into the other one while Android keeps
running. The next start boots the new slot; apps and user data stay as they are. If the
new slot does not come up, GRUB returns to the old one after a few attempts.

What the script does: copies the package to /data/ota_package on the device, tells
update_engine to apply it and shows its progress, then removes the copy. Without --reboot
the new build waits for the next restart, whenever that is. After the restart Android
merges the new slot's data into place in the background; a second update is refused until
that has finished (minutes).

Needs the two-slot disk layout (images built since the evening of 2026-11-16) and a
userdebug build.
"""
import glob
import os
import re
import shlex
import struct
import subprocess
import sys
import time
import zipfile

sys.dont_write_bytecode = True      # no __pycache__ in scripts/
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))     # for python3 -I too
from env_settings import setting  # noqa: E402

AOSP_OUT = setting("AOSP_OUT")
DEVICE_COPY = "/data/ota_package/update.zip"
PUSH_COPY = "/data/local/tmp/update.zip"


def die(message):
    sys.exit(f"ERROR: {message}")


class Device:
    def __init__(self, address):
        self.serial = address if ":" in address else f"{address}:5555"

    def adb(self, *args, timeout=60, check=False):
        r = subprocess.run(["adb", "-s", self.serial, *args], capture_output=True, text=True,
                           timeout=timeout)
        if check and r.returncode != 0:
            die(f"adb {' '.join(args[:2])} ... failed: {(r.stderr or r.stdout).strip()}")
        return r

    def connect(self):
        # "adb connect" exits with 0 on failure and keeps a dead connection of an earlier
        # boot as "already connected"; start from nothing.
        # A device whose network barely works (the notebook's Wi-Fi after hours of uptime)
        # lets "adb connect" hang: that is "not reachable", not a reason for a traceback.
        try:
            subprocess.run(["adb", "disconnect", self.serial], capture_output=True, timeout=20)
            subprocess.run(["adb", "connect", self.serial], capture_output=True, timeout=45)
            return self.adb("shell", "getprop sys.boot_completed", timeout=20).stdout.strip() == "1"
        except subprocess.TimeoutExpired:
            return False

    def sh(self, command, timeout=60):
        """Run a command as root; returns its output (stdout and stderr together)."""
        r = self.adb("shell", "su 0 sh -c " + shlex.quote(command + " 2>&1"), timeout=timeout)
        return r.stdout

    def prop(self, name):
        return self.adb("shell", "getprop " + name).stdout.strip()

    def slot(self):
        return self.prop("ro.boot.slot_suffix").lstrip("_")

    def snapshot_state(self):
        """The updater's state of the two slots: none, initiated, unverified, merging, ..."""
        m = re.search(r"Update state: *(\S+)", self.sh("snapshotctl dump", timeout=120))
        return m.group(1) if m else "unknown"


def payload_in(package):
    """Where the updater's payload sits inside the package, and its description."""
    try:
        with zipfile.ZipFile(package) as z:
            info = z.getinfo("payload.bin")
            headers = z.read("payload_properties.txt").decode()
    except (KeyError, zipfile.BadZipFile):
        die(f"{package} is not an update package for a two-slot device (no payload.bin)")
    if info.compress_type != zipfile.ZIP_STORED:
        die("payload.bin is compressed inside the package; the updater needs it stored")
    with open(package, "rb") as f:
        f.seek(info.header_offset)
        local = f.read(30)
    if local[:4] != b"PK\x03\x04":
        die(f"{package}: no file header where payload.bin should start")
    name_len, extra_len = struct.unpack("<HH", local[26:30])
    return info.header_offset + 30 + name_len + extra_len, info.file_size, headers


def main():
    sys.stdout.reconfigure(line_buffering=True)     # progress also when the output is a file
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    flags = {a for a in sys.argv[1:] if a.startswith("--")}
    if not args or len(args) > 2 or flags - {"--reboot"} or "-h" in sys.argv[1:]:
        print(__doc__.strip())
        return 0 if {"--help", "-h"} & set(sys.argv[1:]) else 2
    dev = Device(args[0])
    if not dev.connect():
        die(f"no booted Android answers at {dev.serial}")

    product, name = dev.prop("ro.product.name"), dev.prop("ro.product.device")
    slot = dev.slot()
    print(f"{product} at {dev.serial}, running from slot {slot or '(none)'}, "
          f"build of {dev.prop('ro.build.date')}")
    if dev.prop("ro.build.ab_update") != "true" or slot not in ("a", "b"):
        die("this build has a single slot and cannot be updated while it runs; "
            "write the disk again with scripts/card-write.sh")

    if len(args) == 2:
        package = args[1]
    else:
        found = glob.glob(os.path.join(AOSP_OUT, "target/product", name, f"{product}-ota.zip"))
        if not found:
            die(f"no {product}-ota.zip in {AOSP_OUT}/target/product/{name}; "
                "build it with: scripts/build-aosp.sh otapackage (see --help)")
        package = found[0]
    if not os.path.isfile(package):
        die(f"no such file: {package}")
    offset, size, headers = payload_in(package)
    total = os.path.getsize(package)
    print(f"package: {package} ({total / 2**20:.0f} MiB, "
          f"made {time.strftime('%Y-%m-%d %H:%M', time.localtime(os.path.getmtime(package)))})")

    # "unverified" is the state of an update that is written and not merged yet: either it
    # waits for the restart (the slot to start next is not the running one), and is then
    # replaced by this one, or Android has just started from it and is about to merge.
    state = dev.snapshot_state()
    waiting = dev.sh("bootctl get-active-boot-slot").strip() != dev.sh("bootctl get-current-slot").strip()
    if state == "merging" or (state == "unverified" and not waiting):
        die(f"the device is still finishing its last update (state: {state}); try again in "
            "a few minutes")
    if waiting:
        print("an update that was written earlier and has not been started is replaced")
    free_kib = dev.sh("df -k /data | tail -1").split()
    if len(free_kib) > 3 and free_kib[3].isdigit() and int(free_kib[3]) * 1024 < total * 1.2:
        die(f"/data has only {int(free_kib[3]) // 1024} MiB free; the package needs "
            f"{total * 1.2 / 2**20:.0f} MiB while it is installed")

    dev.sh("update_engine_client --cancel; update_engine_client --reset_status")

    print("copying the package to the device ...")
    t0 = time.time()
    dev.adb("push", package, PUSH_COPY, timeout=3600, check=True)
    out = dev.sh(f"mv {PUSH_COPY} {DEVICE_COPY} && chown system:cache {DEVICE_COPY} "
                 f"&& chmod 0660 {DEVICE_COPY} && chcon u:object_r:ota_package_file:s0 {DEVICE_COPY}")
    if out.strip():
        die(f"could not put the package into /data/ota_package: {out.strip()}")
    print(f"copied in {time.time() - t0:.0f} s; writing slot {'b' if slot == 'a' else 'a'} ...")

    command = ("update_engine_client --update --follow"
               f" --payload=file://{DEVICE_COPY} --offset={offset} --size={size}"
               f" --headers={shlex.quote(headers)}")
    t0 = time.time()
    p = subprocess.Popen(["adb", "-s", dev.serial, "shell",
                          "su 0 sh -c " + shlex.quote(command + " 2>&1")],
                         stdout=subprocess.PIPE, text=True)
    result, shown, log = None, -1, []
    for line in p.stdout:
        log.append(line.rstrip())
        m = re.search(r"onStatusUpdate\((\w+) \(\d+\), ([\d.]+)\)", line)
        if m:
            step = int(float(m.group(2)) * 10)
            if (m.group(1), step) != shown:
                shown = (m.group(1), step)
                what = m.group(1).replace("UPDATE_STATUS_", "").lower().replace("_", " ")
                print(f"  {time.time() - t0:5.0f} s  {what} {float(m.group(2)) * 100:3.0f}%")
        m = re.search(r"onPayloadApplicationComplete\((.+)\)", line)
        if m:
            result = m.group(1)
    p.wait()
    dev.sh(f"rm -f {DEVICE_COPY}")
    if result is None or "kSuccess" not in result:
        print("\n".join(log[-15:]))
        die(f"the update was not applied: {result or 'the updater gave no result'}. "
            "The running slot is untouched. More in: adb logcat -d -s update_engine")
    print(f"written in {time.time() - t0:.0f} s; slot {slot} keeps running until the next restart")

    if "--reboot" not in flags:
        print(f"Restart to use the new build: adb -s {dev.serial} reboot")
        return 0

    print("restarting ...")
    dev.adb("reboot", timeout=30)
    time.sleep(20)
    t0, up = time.time(), False
    while time.time() - t0 < 900:
        try:
            if dev.connect():
                up = True
                break
        except subprocess.TimeoutExpired:
            pass
        time.sleep(5)
    if not up:
        die("the device did not come back within 15 minutes; look at its screen")
    now = dev.slot()
    print(f"booted {time.time() - t0 + 20:.0f} s after the restart, slot {now}, "
          f"build of {dev.prop('ro.build.date')}")
    if now == slot:
        die(f"still slot {slot}: the new slot did not boot and GRUB returned to the old one")
    t0 = time.time()
    while time.time() - t0 < 1800:
        state = dev.snapshot_state()
        if state == "none":
            print(f"the update is complete (merge finished after {time.time() - t0:.0f} s)")
            return 0
        time.sleep(10)
    print(f"NOTE: the device is still merging the update (state: {state}); it goes on by itself")
    return 0


if __name__ == "__main__":
    sys.exit(main())
