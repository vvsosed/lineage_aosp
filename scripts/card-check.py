#!/usr/bin/env python3
"""Compare a card or USB disk with the disk image it was written from. Reads only. Runs on
the host.

    sudo scripts/card-check.py IMAGE /dev/sdX [OUTDIR]
    scripts/card-check.py IMAGE FILE [OUTDIR]          a card image file needs no sudo

    IMAGE   the disk image the card was written from (disk-vda.img of the notebook product)
    OUTDIR  where the report and the copies go (default:
            $AOSP_WORK/logs/card-check-DATE-TIME; AOSP_WORK: ~/aosp, or what local.env says)

For every partition of IMAGE it reports whether the card still holds the same bytes, and if
not, how many 1 MiB pieces differ and where. Partitions that Android or GRUB write to (EFI,
misc, metadata, cache, persist) are expected to differ; the small ones are copied to OUTDIR,
owned by the user who called sudo, so that they can be examined without root. userdata is
not read: it is encrypted with a key that only the Android installation on the card can use.

The comparison says something only about a disk that still holds the build it was written
with. An update over adb (scripts/notebook-update.py) writes the new build into the other
slot: super and one of each pair of boot partitions then differ from every disk image.

The notebook image keeps the kernel log and logcat of its last three boots on the "bootlog"
partition, which card-write.sh adds (device/x86_64_pc/tm1709/configs/bootlog; images built
before the evening of 2026-11-16 kept them in /bootlog on the cache partition). They are extracted to
OUTDIR/bootlog, from a second copy of the partition whose journal has been replayed: the
newest boot is only in the journal when Android did not shut down cleanly.

Nothing is written to the card: it is opened read-only.
"""
import json
import os
import pwd
import stat
import subprocess
import sys
import time

sys.dont_write_bytecode = True      # no __pycache__ in scripts/
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))     # for python3 -I too
from env_settings import setting  # noqa: E402

MIB = 1 << 20
# Partitions that change while Android runs: bootloader messages, encryption keys and
# checkpoints, the boot logs, GRUB's saved menu entry. Android mounts EFI read-write too,
# which sets the FAT "not cleanly unmounted" flag (first MiB) until a clean shutdown.
WRITTEN_AT_RUN_TIME = {"EFI", "misc", "metadata", "cache", "persist"}
COPY_LIMIT = 64 * MIB       # differing partitions up to this size are copied whole
SAMPLES = 8                 # of larger ones, this many differing 1 MiB pieces are copied


def partitions(path):
    out = subprocess.run(["sfdisk", "--json", path], capture_output=True, text=True)
    if out.returncode != 0:
        sys.exit(f"ERROR: cannot read a partition table from {path}: {out.stderr.strip()}")
    table = json.loads(out.stdout)["partitiontable"]
    sector = table.get("sectorsize", 512)
    return {p.get("name", ""): (p["start"] * sector, p["size"] * sector)
            for p in table["partitions"]}


def main():
    if len(sys.argv) not in (3, 4) or sys.argv[1] in ("-h", "--help"):
        sys.exit(__doc__)
    image, card = sys.argv[1], sys.argv[2]
    mode = os.stat(card).st_mode
    if not (stat.S_ISBLK(mode) or stat.S_ISREG(mode)):
        sys.exit(f"ERROR: {card} is neither a disk nor a file")
    try:
        card_fd = os.open(card, os.O_RDONLY)
    except PermissionError:
        sys.exit(f"ERROR: no permission to read {card}; run this with sudo")

    uid = int(os.environ.get("SUDO_UID", os.getuid()))
    gid = int(os.environ.get("SUDO_GID", os.getgid()))
    if len(sys.argv) == 4:
        outdir = sys.argv[3]
    else:
        outdir = os.path.join(setting("AOSP_WORK", home=pwd.getpwuid(uid).pw_dir), "logs",
                              time.strftime("card-check-%Y%m%d-%H%M%S"))
    os.makedirs(outdir, exist_ok=True)
    report = open(os.path.join(outdir, "report.txt"), "w")

    def say(text=""):
        print(text, flush=True)
        report.write(text + "\n")

    def save(name, data):
        with open(os.path.join(outdir, name), "wb") as f:
            f.write(data)

    in_image, on_card = partitions(image), partitions(card)
    say(f"image: {image}")
    say(f"card:  {card}")
    say(f"copies and this report: {outdir}")
    say()
    table = subprocess.run(["sfdisk", "--dump", card], capture_output=True, text=True).stdout
    save("partition-table.txt", table.encode())
    save("first-mib.card.bin", os.pread(card_fd, MIB, 0))

    damaged = []
    with open(image, "rb") as img:
        for name, (start, size) in sorted(in_image.items(), key=lambda kv: kv[1][0]):
            label = f"{name:12s} {size // MIB:5d} MiB  "
            if name not in on_card:
                say(label + "MISSING on the card")
                damaged.append(name)
                continue
            c_start, c_size = on_card[name]
            if (c_start, c_size) != (start, size):
                say(label + f"MOVED or resized on the card (starts at byte {c_start}, "
                            f"{c_size // MIB} MiB); comparing what overlaps")
                damaged.append(name)
            length = min(size, c_size)
            print(label + "reading ...", end="\r", flush=True)
            differing, whole = [], bytearray()
            keep_whole = length <= COPY_LIMIT
            for off in range(0, length, MIB):
                n = min(MIB, length - off)
                img.seek(start + off)
                want = img.read(n)
                got = os.pread(card_fd, n, c_start + off)
                if keep_whole:
                    whole += got
                if got != want:
                    differing.append(off)
                    if not keep_whole and len(differing) <= SAMPLES:
                        save(f"{name}.at-{off // MIB}MiB.card.bin", got)
            pieces = (length + MIB - 1) // MIB
            if not differing:
                say(label + "identical                    ")
                continue
            where = ", ".join(str(o // MIB) for o in differing[:12])
            if len(differing) > 12:
                where += ", ..."
            expected = name in WRITTEN_AT_RUN_TIME
            note = "expected, Android or GRUB writes here" if expected else "MUST NOT differ"
            say(label + f"differs in {len(differing)} of {pieces} MiB pieces ({note}); "
                        f"pieces, counted in MiB from the partition start: {where}")
            if keep_whole:
                save(f"{name}.card.img", bytes(whole))
            if not expected:
                damaged.append(name)

    # The boot logs: on the partition "bootlog", which only the card has, or in /bootlog
    # on the cache partition of an older image (copied above, because it differs).
    logs_on, logs_dir = None, "/"
    if "bootlog" in on_card and on_card["bootlog"][1] <= COPY_LIMIT:
        b_start, b_size = on_card["bootlog"]
        whole = bytearray()
        for off in range(0, b_size, MIB):
            whole += os.pread(card_fd, min(MIB, b_size - off), b_start + off)
        save("bootlog.card.img", bytes(whole))
        say(f"{'bootlog':12s} {b_size // MIB:5d} MiB  only on the card; copied")
        logs_on = "bootlog"
    elif os.path.exists(os.path.join(outdir, "cache.card.img")):
        logs_on, logs_dir = "cache", "/bootlog"
    if logs_on:
        # e2fsck replays the journal; it works on a second copy and never sees the card.
        replayed = os.path.join(outdir, f"{logs_on}.replayed.img")
        with open(os.path.join(outdir, f"{logs_on}.card.img"), "rb") as src, \
                open(replayed, "wb") as dst:
            dst.write(src.read())
        logs = os.path.join(outdir, "bootlog")
        os.makedirs(logs, exist_ok=True)
        try:
            fsck = subprocess.run(["e2fsck", "-fy", replayed], capture_output=True, text=True)
            save(f"{logs_on}.e2fsck.txt", (fsck.stdout + fsck.stderr).encode())
            subprocess.run(["debugfs", "-R", f"rdump {logs_dir} {logs}", replayed],
                           capture_output=True, text=True)
            found = logs if logs_dir == "/" else os.path.join(logs, "bootlog")
            boots = sorted(d for d in os.listdir(found)
                           if d.startswith("boot-")) if os.path.isdir(found) else []
            say(f"boot logs on the {logs_on} partition: {', '.join(boots) or 'none'}"
                f" (e2fsck exit {fsck.returncode}); extracted to {found}")
        except FileNotFoundError as e:
            say(f"boot logs not extracted: {e.filename} is not installed")

    for name in sorted(set(on_card) - set(in_image) - {"bootlog"}):
        say(f"{name:12s} {on_card[name][1] // MIB:5d} MiB  only on the card, not read")

    if "misc" in on_card:
        # The bootloader message: what Android asked for before its last restart.
        raw = os.pread(card_fd, 2048, on_card["misc"][0])
        words = [w.decode("ascii", "replace") for w in raw.replace(b"\n", b"\0").split(b"\0")
                 if len(w) >= 3 and all(32 <= b < 127 for b in w)]
        say()
        say("bootloader message in misc: " + (" | ".join(words) if words else "(empty)"))

    say()
    if damaged:
        say("RESULT: the card differs from the image where it must not: " + ", ".join(damaged))
        say("        (as it does by design once it has been updated over adb: see --help)")
    else:
        say("RESULT: every partition that must not change is identical to the image.")
    report.close()
    os.close(card_fd)
    if uid != os.getuid():
        for root, _dirs, files in os.walk(outdir):
            os.chown(root, uid, gid)
            for f in files:
                os.chown(os.path.join(root, f), uid, gid)
    return 1 if damaged else 0


if __name__ == "__main__":
    sys.exit(main())
