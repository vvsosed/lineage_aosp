#!/usr/bin/env python3
"""Check the Android that is running on the notebook, over adb. Runs on the host.

    scripts/notebook-check.py ADDRESS                check the boot that is running now
    scripts/notebook-check.py ADDRESS --restarts N   then restart N times, checking each boot

    ADDRESS  the notebook's address, as Settings -> About shows it (port 5555 is assumed)

A disk can return wrong data without reporting an error (the USB card reader that the
notebook ran from until 2026-11-17 did, see README.md), and Android then runs with a
damaged copy of a file in memory until the next boot. So a boot that completes is not
proof of a good boot. For each boot this script reports:

  - where the system disk is: on the internal SATA controller (the SSD in the M.2 slot),
    an NVMe disk (an Intel NUC) or on USB
  - the other internal disks (the notebook's SATA hard disk) and where Android has mounted
    them for the Files app; NVMe disks are never mounted (images built before 2026-11-19 detached it at every boot with
    tm1709-diskguard instead, and print that service's line)
  - I/O and file system errors in the kernel log; with the system disk on USB also every
    USB device that was reset or unplugged
  - whether the Wi-Fi chip's firmware has stopped answering its driver (the notebook's
    RTL8821CE does that with the driver's deep power-save mode on; this image switches
    the mode off on the kernel command line)
  - processes that crashed since boot (listed only: a crash while every file compares
    equal is a fault of the software, not of the disk)
  - processes that Android declared "not responding" since boot (listed only: a process
    that took too long to start or to answer; a car build closes such a process at once,
    and the map card of the home screen then starts its app again a few seconds later)
  - every file of the system partitions, and every file inside the mounted APEX modules,
    compared with the build output by SHA-256. Files that this boot has already read are
    compared as the system uses them (from memory); the rest are read from the disk.

The lists of hashes are made from out/target/product/<device> of the device that the
notebook reports, and kept in $AOSP_WORK/logs/notebook-check/. The report, the kernel log and
the crash log of every boot go to $AOSP_WORK/logs/notebook-check-DATE-TIME/ (AOSP_WORK: ~/aosp,
or what local.env says).

With --restarts the script restarts the notebook itself (adb reboot). It stops when the
notebook does not come back to the network within ten minutes.

Exit code: 0 when every boot checked was clean, 1 otherwise.
"""
import hashlib
import io
import os
import re
import shlex
import subprocess
import sys
import tempfile
import time
import zipfile

sys.dont_write_bytecode = True      # no __pycache__ in scripts/
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))     # for python3 -I too
from env_settings import setting  # noqa: E402

WORK = setting("AOSP_WORK")
OUT = setting("AOSP_OUT")
PARTITIONS = ("system", "system_ext", "product", "vendor")
KERNEL_ERRORS = re.compile(
    r"I/O error|critical (medium|target) error|EXT4-fs error|erofs: .*(error|corrupt)"
    r"|verity.*(corrupt|mismatch)")
# A fault only while the system disk is on USB. With the system on an
# internal disk, a memory stick that is pulled out writes the same lines.
USB_EVENTS = re.compile(r"reset (high|full|low)-speed USB|USB disconnect")
# The Wi-Fi driver getting no answer from the chip's firmware. A line or two happen in a
# good boot; once the firmware is stuck they come every two seconds without end.
WIFI_FAULT = re.compile(r"rtw88.*(failed to leave lps state|failed to send h2c command"
                        r"|failed to ack driver)")
WIFI_FAULT_LIMIT = 10
# An "application not responding" entry of Android's event log: process name and reason
NOT_RESPONDING = re.compile(r"am_anr\s*: \[\d+,\d+,([^,]+),\d+,(.*)\]\s*$")
BOOT_TIMEOUT = 600
# Prints the disk that holds the system: its name, "usb", "sata", "nvme" or "other", and its
# model.
SYSTEM_DISK = r"""
dev=$(readlink -f /dev/block/by-name/super); sys=$(readlink -f /sys/class/block/${dev##*/})
sys=${sys%/*}
case $sys in */usb[0-9]*/*) how=usb ;; */ata[0-9]*/host*) how=sata ;; */nvme/nvme*) how=nvme ;; *) how=other ;; esac
echo "${sys##*/} $how $(cat $sys/device/model 2>/dev/null)"
"""
# One line per SATA or NVMe disk: NAME|MODEL|where vold has mounted its partitions (mount point,
# file system, "rw" or "ro"; vold's device for partition 8:1 is /dev/block/vold/public:8,1).
INTERNAL_DISKS = r"""
for d in /sys/block/sd* /sys/block/nvme*; do
    case $(readlink -f $d) in */ata[0-9]*/host*|*/nvme/nvme*) ;; *) continue ;; esac
    n=${d##*/}; m=""
    for p in $d/$n[0-9p]*; do
        [ -e $p/dev ] || continue
        line=$(grep "^/dev/block/vold/public:$(tr : , < $p/dev) " /proc/mounts | head -1)
        [ -n "$line" ] && m="$m $(echo "$line" | cut -d' ' -f2,3) $(echo "$line" | cut -d' ' -f4 | cut -d, -f1);"
    done
    echo "$n|$(cat $d/device/model)|$m"
done
"""


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def files_under(top):
    for root, _dirs, files in os.walk(top):
        for name in sorted(files):
            path = os.path.join(root, name)
            if os.path.isfile(path) and not os.path.islink(path):
                yield path


def image_manifest(product_out):
    # build.prop holds the build date: it differs after every rebuild of the same sources.
    lines = []
    for part in PARTITIONS:
        for path in files_under(os.path.join(product_out, part)):
            if os.path.basename(path) != "build.prop":
                lines.append(f"{sha256(path)}  /{os.path.relpath(path, product_out)}\n")
    return lines


def apex_manifest(product_out, work):
    """Hashes of the files inside each APEX, under the path they have when mounted.

    apexd mounts a module through a loop device with direct I/O, so the mounted file system
    has a page cache of its own: checking the .apex file does not check what processes use.
    """
    lines, skipped = [], []
    for part in PARTITIONS:
        d = os.path.join(product_out, part, "apex")
        for name in sorted(os.listdir(d)) if os.path.isdir(d) else []:
            if not name.endswith((".apex", ".capex")):
                continue
            z = zipfile.ZipFile(os.path.join(d, name))
            if name.endswith(".capex"):
                z = zipfile.ZipFile(io.BytesIO(z.read("original_apex")))
            pb = z.read("apex_manifest.pb")     # field 1 (tag 0x0a): the module name
            module = pb[2:2 + pb[1]].decode()
            payload = z.read("apex_payload.img")
            if pb[0] != 0x0A or payload[0x438:0x43A] != b"\x53\xef":    # not ext4
                skipped.append(module)
                continue
            img, tree = os.path.join(work, "payload.img"), os.path.join(work, module)
            with open(img, "wb") as f:
                f.write(payload)
            os.makedirs(tree)
            subprocess.run(["debugfs", "-R", f"rdump / {tree}", img],
                           capture_output=True, check=True)
            for path in files_under(tree):
                lines.append(f"{sha256(path)}  /apex/{module}/{os.path.relpath(path, tree)}\n")
    return lines, skipped


def manifests(device, say):
    product_out = os.path.join(OUT, "target", "product", device)
    prop = os.path.join(product_out, "system", "build.prop")
    if not os.path.isfile(prop):
        sys.exit(f"ERROR: no build output for {device} at {product_out}")
    built = re.search(r"^ro\.build\.date\.utc=(\d+)", open(prop).read(), re.M).group(1)
    # The build date alone does not name a build: an incremental rebuild keeps it and still
    # replaces files. The time of the newest file does change.
    newest = max(int(os.path.getmtime(path)) for part in PARTITIONS
                 for path in files_under(os.path.join(product_out, part)))
    cache = os.path.join(WORK, "logs", "notebook-check", f"{device}-{built}-{newest}")
    image_list = os.path.join(cache, "image-files.sha256")
    apex_list = os.path.join(cache, "apex-files.sha256")
    if not (os.path.isfile(image_list) and os.path.isfile(apex_list)):
        say(f"making the lists of hashes from {product_out} (a minute or two) ...")
        os.makedirs(cache, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=cache) as work:
            apex, skipped = apex_manifest(product_out, work)
        if skipped:
            say(f"  not unpacked (payload is not ext4): {', '.join(skipped)}")
        with open(apex_list, "w") as f:
            f.writelines(apex)
        with open(image_list, "w") as f:
            f.writelines(image_manifest(product_out))
    return built, image_list, apex_list


class Notebook:
    def __init__(self, address):
        self.serial = address if ":" in address else address + ":5555"

    def adb(self, *args, timeout=60):
        return subprocess.run(["adb", "-s", self.serial, *args], capture_output=True,
                              text=True, errors="replace", timeout=timeout)

    def sh(self, command, timeout=60):
        """Run a command as root; returns its output."""
        return self.adb("shell", "su 0 sh -c " + shlex.quote(command), timeout=timeout).stdout

    def prop(self, name):
        return self.adb("shell", "getprop", name).stdout.strip()

    def connect(self):
        subprocess.run(["adb", "disconnect", self.serial], capture_output=True)
        try:
            out = subprocess.run(["adb", "connect", self.serial], capture_output=True,
                                 text=True, timeout=10).stdout
        except subprocess.TimeoutExpired:
            return False
        return "connected to" in out and self.adb("get-state").stdout.strip() == "device"

    def wait_for_boot(self, timeout):
        """True once sys.boot_completed is 1; False if that does not happen in time."""
        deadline = time.time() + timeout
        while time.time() < deadline:
            try:
                if self.connect() and self.prop("sys.boot_completed") == "1":
                    return True
            except subprocess.TimeoutExpired:
                pass
            time.sleep(5)
        return False


def check_boot(nb, outdir, say):
    """Check the running boot; returns the list of problems found."""
    problems = []
    device = nb.prop("ro.product.device")
    built, image_list, apex_list = manifests(device, say)
    # The boot log service counts the boots (on the cache partition in single-slot images).
    boot = nb.sh("cat /mnt/vendor/bootlog/count 2>/dev/null"
                 " || cat /cache/bootlog/count 2>/dev/null").strip() or "?"
    uptime = nb.sh("cut -d' ' -f1 /proc/uptime").strip()
    slot = nb.prop("ro.boot.slot_suffix")
    say(f"{nb.prop('ro.product.name')}, boot number {boot} of this disk, "
        + (f"slot {slot.lstrip('_')}, " if slot else "") + f"up for {uptime} s")
    if nb.prop("ro.build.date.utc") != built:
        say("NOTE: the disk holds another build than the build output; files that the "
            "rebuild changed will be reported as damaged")

    disk, how, model = (nb.sh(SYSTEM_DISK).strip().split(None, 2) + ["?", "other", ""])[:3]
    where = {"usb": "on USB", "sata": "on the internal SATA controller",
             "nvme": "an internal NVMe disk"}.get(how, "not on USB, SATA or NVMe")
    say(f"system disk: {disk}, {where}" + (f" ({model.strip()})" if model.strip() else ""))
    for line in nb.sh(INTERNAL_DISKS).splitlines():
        name, _, rest = line.partition("|")
        model, _, mounts = rest.partition("|")
        if name.strip() and name.strip() != disk:
            say(f"internal disk {name.strip()} ({model.strip() or '?'}): "
                + (f"mounted for the Files app:{mounts.rstrip().rstrip(';')}" if mounts.strip()
                   else "visible to Android, no volume of it mounted"))
    for line in nb.sh("dmesg | grep tm1709-diskguard:").splitlines():
        say("internal disks: " + line.split("tm1709-diskguard:", 1)[1].strip())

    tag = f"boot-{boot}"
    dmesg = nb.sh("dmesg")
    with open(os.path.join(outdir, tag + ".kernel.txt"), "w") as f:
        f.write(dmesg)
    usb_events = [line for line in dmesg.splitlines() if USB_EVENTS.search(line)]
    errors = [line for line in dmesg.splitlines() if KERNEL_ERRORS.search(line)]
    if how not in ("sata", "nvme"):
        errors = [line for line in dmesg.splitlines()
                  if KERNEL_ERRORS.search(line) or USB_EVENTS.search(line)]
    say(f"kernel log: {len(errors)} I/O or file system error lines")
    for line in errors[:5]:
        say("    " + line[:160])
    if how in ("sata", "nvme") and usb_events:
        say(f"USB devices reset or unplugged since boot (not counted, the system disk is "
            f"not on USB): {len(usb_events)}")
        for line in usb_events[:5]:
            say("    " + line[:160])
    if errors:
        problems.append(f"{len(errors)} error lines in the kernel log")

    deep_off = nb.sh("cat /sys/module/rtw88_core/parameters/disable_lps_deep").strip()
    if deep_off in ("Y", "N"):
        wifi = [line for line in dmesg.splitlines() if WIFI_FAULT.search(line)]
        say("Wi-Fi driver: deep power save "
            + ("off" if deep_off == "Y" else "ON (an image without the setting)")
            + f", {len(wifi)} lines about the chip's firmware not answering")
        for line in wifi[:2] + wifi[2:][-1:]:
            say("    " + line[:160])
        if len(wifi) > WIFI_FAULT_LIMIT:
            problems.append("the Wi-Fi chip's firmware does not answer its driver")

    crash = nb.sh("logcat -b crash -d", timeout=120)
    with open(os.path.join(outdir, tag + ".crashes.txt"), "w") as f:
        f.write(crash)
    crashed = {}
    for name in re.findall(r">>> (\S+) <<<|FATAL EXCEPTION.*\n.*Process: ([^,\s]+)", crash):
        crashed[name[0] or name[1]] = crashed.get(name[0] or name[1], 0) + 1
    say("crashes since boot (not counted): "
        + (", ".join(f"{n} ({c})" for n, c in crashed.items()) or "none"))

    anr = [line for line in nb.sh("logcat -b events -d", timeout=120).splitlines()
           if NOT_RESPONDING.search(line)]
    slow = {}
    for line in anr:
        name, reason = NOT_RESPONDING.search(line).groups()
        kind = ("too slow to start" if "failed to complete startup" in reason
                else "no answer to input" if "Input dispatching" in reason
                else "other")
        slow[(name, kind)] = slow.get((name, kind), 0) + 1
    if anr:
        with open(os.path.join(outdir, tag + ".not-responding.txt"), "w") as f:
            f.write("\n".join(anr) + "\n")
    say("not responding since boot (not counted): "
        + (", ".join(f"{n} ({k}{', ' + str(c) + ' times' if c > 1 else ''})"
                     for (n, k), c in slow.items()) or "none"))

    for what, listing in (("system partitions", image_list), ("APEX modules", apex_list)):
        remote = "/data/local/tmp/check-" + os.path.basename(listing)
        nb.adb("push", listing, remote)
        total = sum(1 for _ in open(listing))
        print(f"files of the {what}: checking {total} ...", end="\r", flush=True)
        out = nb.sh(f"cd / && sha256sum -c {remote} 2>&1 | grep -v ': OK$'", timeout=1800)
        bad = [line.split(": ")[0] for line in out.splitlines() if ": " in line
               and not line.startswith("sha256sum: WARNING")]
        say(f"files of the {what}: {total} checked, {len(bad)} wrong          ")
        for path in bad[:10]:
            say("    " + path)
        if bad:
            with open(os.path.join(outdir, f"{tag}.wrong-files.txt"), "a") as f:
                f.write(out)
            problems.append(f"{len(bad)} wrong files of the {what}")
    say("RESULT: " + ("clean boot" if not problems else "; ".join(problems)))
    return problems


def main():
    args = sys.argv[1:]
    restarts = 0
    if "--restarts" in args:
        i = args.index("--restarts")
        restarts = int(args[i + 1])
        del args[i:i + 2]
    if len(args) != 1 or args[0].startswith("-"):
        sys.exit(__doc__)
    nb = Notebook(args[0])
    outdir = os.path.join(WORK, "logs", time.strftime("notebook-check-%Y%m%d-%H%M%S"))
    os.makedirs(outdir)
    report = open(os.path.join(outdir, "report.txt"), "w")

    def say(text=""):
        print(text, flush=True)
        report.write(text + "\n")
        report.flush()

    say(f"report and logs: {outdir}")
    if not nb.wait_for_boot(60):
        sys.exit(f"ERROR: no booted Android at {nb.serial}")
    # Counted separately: a restart that never comes back ends the run, so the boots that
    # were not tried must not be counted as clean ones.
    clean = failed = 0
    lost = False
    for n in range(restarts + 1):
        if n:
            say()
            say(f"--- restart {n} of {restarts}")
            started = time.time()
            nb.adb("reboot")
            time.sleep(20)
            if not nb.wait_for_boot(BOOT_TIMEOUT):
                say(f"RESULT: the notebook did not come back to the network within "
                    f"{BOOT_TIMEOUT // 60} minutes. Look at its screen; if Android is up "
                    "without Wi-Fi, its boot log says why: after the next good start, "
                    "adb shell su 0 ls /mnt/vendor/bootlog")
                lost = True
                break
            say(f"back after {time.time() - started:.0f} s")
            time.sleep(30)      # let the start of the user's apps finish
        if check_boot(nb, outdir, say):
            failed += 1
        else:
            clean += 1
    if restarts:
        say()
        summary = f"{clean} clean boots, {failed} with problems"
        if lost:
            summary += (f"; restart {n} of {restarts} did not come back, "
                        f"{restarts - n} not tried")
        say(summary)
    return 1 if failed or lost else 0


if __name__ == "__main__":
    sys.exit(main())
