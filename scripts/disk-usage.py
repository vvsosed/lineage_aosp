#!/usr/bin/env python3
"""What the project's working folder holds, part by part. Reads only; deletes nothing.

    scripts/disk-usage.py [--json]
    scripts/disk-usage.py --paths PRODUCT [--shared-folder] [--print0]   one product's files in the build output
    scripts/disk-usage.py --variants arm|x86|common|host [--print0]      Soong's folders of one kind
    scripts/disk-usage.py --hook session-start|session-end               for Claude Code's hooks

For a decision about what to remove (.claude/skills/cleanup/SKILL.md): the working folder
($AOSP_WORK) by part, the build output by product, Soong's intermediates by architecture, the
VMs' disk files with what each gives back at most, ccache, and what the project fills outside
the folder (Docker's images, the desktop's file indexer). Seconds while the kernel still has
the folder's file names in memory, minutes after a restart.

--paths goes by the exact product name (lineage_J606L is not lineage_J606L_car). Which folder of
out/target/product is the product's comes from the build's own files, not from its name
(aosp_vm_x86_64 builds into virtio_x86_64). A folder that another product uses too is left out
and named on the standard error output; --shared-folder lists it. Both lists are for looking
at and counting before anything is removed. The intermediates of an architecture belong to all
its products, the common and host ones to every product.

--hook is one look at the free space of the working folder's disk, no walk. It says nothing
while that is at or above $AOSP_FREE_WARN_GIB (env.sh, local.env), and nothing on a PC without
the working folder. Below it, session-start prints the JSON that gives Claude a line of
context (so that the session begins with the offer to clean up), and session-end sends a
desktop notification: when a session ends, nobody is there to run the skill.

Sizes are what `du` says, with two differences: only files are counted, and a file with
several names once. On a compressed file system that is the size before compression, and a
copy that shares its pieces with the original counts in full (docs/notes/build.md has the
story of 2026-12-19).
"""
import argparse
import json
import os
import re
import subprocess
import sys
import time

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from env_settings import setting  # noqa: E402

GIB = 1 << 30
MIB = 1 << 20
PRODUCT = re.compile(r"(?:aosp|lineage)_[A-Za-z0-9_]+")
KINDS = ("arm", "x86", "common", "host")


class Counter:
    """Occupied bytes of files below a folder; an inode with several names counts once."""

    def __init__(self):
        self.seen = set()

    def file(self, st):
        if st.st_nlink > 1:
            key = (st.st_dev, st.st_ino)
            if key in self.seen:
                return 0
            self.seen.add(key)
        return st.st_blocks * 512

    def tree(self, path, each=None, skip=()):
        """each(entry, stat, bytes): called for every file, for sums of another kind.
        skip: paths below that are counted elsewhere."""
        total = 0
        stack = [path]
        while stack:
            try:
                entries = list(os.scandir(stack.pop()))
            except OSError:
                continue
            for e in entries:
                if e.path in skip:
                    continue
                try:
                    if e.is_dir(follow_symlinks=False):
                        stack.append(e.path)
                        continue
                    st = e.stat(follow_symlinks=False)
                except OSError:
                    continue
                n = self.file(st)
                total += n
                if each:
                    each(e, st, n)
        return total

    def entry(self, path):
        try:
            if os.path.isdir(path) and not os.path.islink(path):
                return self.tree(path)
            return self.file(os.lstat(path))
        except OSError:
            return 0


def run(command, timeout=60):
    try:
        r = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=timeout)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return r.stdout if r.returncode == 0 else None


def names(folder):
    try:
        return sorted(os.listdir(folder))
    except OSError:
        return []


def file_system(path):
    """Size and free space of the file system that holds path, and how it stores data."""
    info = {"path": path, "type": "", "compress": "", "data_profile": "", "size": None, "free": None}
    if not path or not os.path.isdir(path):
        return info
    v = os.statvfs(path)
    info["size"], info["free"] = v.f_blocks * v.f_frsize, v.f_bavail * v.f_frsize
    real, best = os.path.realpath(path), ""
    try:
        with open("/proc/self/mountinfo") as f:
            lines = f.read().splitlines()
    except OSError:
        lines = []
    for line in lines:
        left, _, right = line.partition(" - ")
        fields, fs = left.split(), right.split()
        if len(fields) < 6 or len(fs) < 3 or fs[0] == "autofs":
            continue
        mount = fields[4].replace("\\040", " ")
        if (real == mount or real.startswith(mount.rstrip("/") + "/")) and len(mount) >= len(best):
            best = mount
            info["type"] = fs[0]
            options = fields[5].split(",") + fs[2].split(",")
            info["compress"] = next((o.split("=", 1)[1] for o in options if o.startswith(("compress=", "compress-force="))), "")
    text = run(["btrfs", "filesystem", "df", path])     # fails on another file system
    m = re.search(r"^Data, (\w+):", text or "", re.M)
    if m:
        info["data_profile"] = m.group(1)
    return info


def variant_kind(name):
    """The kind of a folder of Soong's intermediates, None for a folder that is not a variant.
    A folder named "android" is none: it is a folder of the source tree or of generated code."""
    if re.match(r"linux_(glibc|musl|bionic)(_|$)", name):
        return "host"
    if not name.startswith("android_"):
        return None
    if "_native_bridge_" in name:
        return "x86"            # arm code for an x86 device
    if re.match(r"android(_[a-z0-9]+)*?_arm(64)?_", name):
        return "arm"
    if re.match(r"android(_[a-z0-9]+)*?_x86(_64)?_", name):
        return "x86"
    if re.match(r"android(_[a-z0-9]+)*?_common(_|$)", name):
        return "common"
    return None


def variants(folder):
    """Every variant folder below Soong's intermediates as (kind, path), and every file that
    lies outside one as (None, path)."""
    stack = [folder]
    while stack:
        try:
            entries = list(os.scandir(stack.pop()))
        except OSError:
            continue
        for e in entries:
            if e.is_dir(follow_symlinks=False):
                kind = variant_kind(e.name)
                if kind:
                    yield kind, e.path
                else:
                    stack.append(e.path)
            else:
                yield None, e.path


def intermediates(folder, counter):
    sums = dict.fromkeys(KINDS + ("other",), 0)
    for kind, path in variants(folder):
        sums[kind or "other"] += counter.entry(path)
    return sums


def analysis_entries(out):
    """{product: [paths]}: the entries of out and out/soong that carry a product's name."""
    found = {}
    for folder in (out, os.path.join(out, "soong")):
        for n in names(folder):
            m = PRODUCT.search(n)
            if m:
                found.setdefault(m.group(0), []).append(os.path.join(folder, n))
    return found


def product_folders(out):
    """{folder of out/target/product: products that use it}, by the build's own files: DeviceName
    in out/soong/soong.PRODUCT.variables, and the products named by the folder's own file names
    (build_fingerprint-PRODUCT.txt). A product's name does not tell its folder."""
    users = {n: set() for n in names(os.path.join(out, "target/product"))}
    for n in names(os.path.join(out, "soong")):
        m = re.fullmatch(r"soong\.(" + PRODUCT.pattern + r")\.variables", n)
        if not m:
            continue
        try:
            with open(os.path.join(out, "soong", n)) as f:
                device = json.load(f).get("DeviceName")
        except (OSError, ValueError, AttributeError):
            continue
        if device in users:
            users[device].add(m.group(1))
    for device in users:
        for n in names(os.path.join(out, "target/product", device)):
            m = PRODUCT.search(n)
            if m:
                users[device].add(m.group(0))
    return users


def product_paths(out, product, shared_folder):
    found = analysis_entries(out)
    if not PRODUCT.fullmatch(product):
        sys.exit(f"{product!r} is no product's name (aosp_NAME or lineage_NAME); "
                 f"products with files in {out}: {', '.join(sorted(found)) or 'none'}")
    paths = list(found.get(product, []))
    left_out = False
    for device, users in sorted(product_folders(out).items()):
        if product not in users:
            continue
        folder = os.path.join(out, "target/product", device)
        others = sorted(users - {product})
        if others and not shared_folder:
            left_out = True
            print(f"NOT LISTED: {folder} is also the product folder of {', '.join(others)}. "
                  "Look at what it holds; --shared-folder lists it too.", file=sys.stderr)
        else:
            paths.append(folder)
    if not paths and not left_out:
        sys.exit(f"no files of {product} in {out}; products with files: {', '.join(sorted(found)) or 'none'}")
    return paths


def collect():
    work = setting("AOSP_WORK")
    out = setting("AOSP_OUT")
    counter = Counter()
    d = {"work": file_system(work), "source": file_system(setting("AOSP_ROOT")), "out": out}

    # The build output in pieces; "counted" keeps the rest of it from counting them again.
    d["products"] = sorted(({"device": n, "bytes": counter.tree(os.path.join(out, "target/product", n)), "products": sorted(users)}
                            for n, users in product_folders(out).items()), key=lambda p: -p["bytes"])
    d["intermediates"] = intermediates(os.path.join(out, "soong/.intermediates"), counter)
    counted = {os.path.join(out, "target/product"), os.path.join(out, "soong/.intermediates")}
    analysis = {}
    for product, paths in analysis_entries(out).items():
        analysis[product] = sum(counter.entry(path) for path in paths)
        counted.update(paths)
    d["analysis"] = dict(sorted(analysis.items(), key=lambda kv: -kv[1]))
    d["out_rest"] = counter.tree(out, skip=counted)
    out_total = sum(p["bytes"] for p in d["products"]) + sum(d["intermediates"].values()) + sum(analysis.values()) + d["out_rest"]

    # ccache marks a use with the file's modification time.
    limit = time.time() - 30 * 86400
    old = [0]

    def aged(_entry, st, n):
        if st.st_mtime < limit:
            old[0] += n

    cc = os.path.join(work, "ccache")
    d["ccache"] = {"bytes": counter.tree(cc, aged), "unused_30d_bytes": old[0], "max_size": ""}
    try:
        with open(os.path.join(cc, "ccache.conf")) as f:
            m = re.search(r"^\s*max_size\s*=\s*(\S+)", f.read(), re.M)
            d["ccache"]["max_size"] = m.group(1) if m else ""
    except OSError:
        pass

    parts = {}
    disks = []
    for n in names(work):
        path = os.path.join(work, n)
        if os.path.realpath(path) == os.path.realpath(out):
            parts[n] = out_total
        elif n == "ccache":
            parts[n] = d["ccache"]["bytes"]
        else:
            parts[n] = counter.entry(path)
        if n.startswith("vm") and os.path.isdir(path):
            for f in names(path):
                if f.endswith((".img", ".qcow2")):
                    st = os.lstat(os.path.join(path, f))
                    disks.append({"path": os.path.join(n, f), "apparent": st.st_size, "allocated": st.st_blocks * 512,
                                  "exclusive": None, "stand_in": f.startswith("disk-at-")})
    d["parts"] = [{"name": n, "bytes": b} for n, b in sorted(parts.items(), key=lambda kv: -kv[1])]
    d["total"] = sum(parts.values())

    # What a disk file shares with no other file is the most that its removal gives back; a
    # folder's files together occupy their own pieces and the shared ones once.
    row = re.compile(r"\s*(\d+)\s+(\d+)\s+(\d+|-)\s+(.+)$")
    text = run(["btrfs", "filesystem", "du", "--raw"] + [os.path.join(work, v["path"]) for v in disks]) if disks else None
    for m in filter(None, map(row.match, (text or "").splitlines())):
        for v in disks:
            if os.path.join(work, v["path"]) == m.group(4):
                v["exclusive"] = int(m.group(2))
    d["vm_disks"] = sorted(disks, key=lambda v: -v["allocated"])
    folders = sorted({os.path.join(work, os.path.dirname(v["path"])) for v in disks})
    text = run(["btrfs", "filesystem", "du", "-s", "--raw"] + folders) if folders else None
    d["vm_folders"] = {os.path.basename(m.group(4)): int(m.group(2)) + int(m.group(3))
                       for m in filter(None, map(row.match, (text or "").splitlines()))
                       if m.group(4) in folders and m.group(3) != "-"}
    d["qemu_running"] = run(["pgrep", "qemu"]) is not None

    text = run(["docker", "system", "df"], timeout=30)
    d["docker"] = text.strip() if text else None

    home = os.path.expanduser("~")
    d["indexer"] = None
    try:
        index = os.lstat(os.path.join(home, ".local/share/baloo/index"))
        excluded = False
        try:
            with open(os.path.join(home, ".config/baloofilerc")) as f:
                for line in f:
                    if line.startswith("exclude folders"):
                        for folder in line.split("=", 1)[1].split(","):
                            folder = folder.strip().replace("$HOME", home)
                            if os.path.isabs(folder):       # an empty item is no folder: realpath("") is the current one
                                excluded |= (os.path.realpath(work) + "/").startswith(os.path.realpath(folder).rstrip("/") + "/")
        except OSError:
            pass
        d["indexer"] = {"index_bytes": index.st_blocks * 512, "excludes_work": excluded}
    except OSError:
        pass
    return d


def hook(event):
    """For Claude Code's SessionStart and SessionEnd hooks: quick, and silent unless space is short."""
    work = setting("AOSP_WORK")
    try:
        v = os.statvfs(work)
        mark = float(setting("AOSP_FREE_WARN_GIB"))
    except (OSError, ValueError):
        return
    free = v.f_bavail * v.f_frsize / GIB
    if free >= mark:
        return
    if event == "session-start":
        text = (f"The disk of the project's working folder {work} has {free:.0f} GiB free, below the mark of {mark:.0f} GiB "
                "(AOSP_FREE_WARN_GIB). Say so in your first reply and offer the project's cleanup skill before any build; "
                "remove nothing without the user's word.")
        json.dump({"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": text}}, sys.stdout)
    else:
        run(["notify-send", "--app-name=Claude Code", f"Android work disk: {free:.0f} GiB free",
             f"{work} is below the mark of {mark:.0f} GiB. Run /cleanup in the next session of this project."], timeout=5)


def gib(n):
    if n is None:
        return f"{'unknown':>12}"
    return f"{n / GIB:8.1f} GiB" if n >= GIB / 20 else f"{n / MIB:8.0f} MiB"


def rows(pairs):
    """One line per (bytes, text); what is below 1 MiB (a leftover text file) only as a count."""
    small = 0
    for n, text in pairs:
        if n >= MIB:
            print(f"  {gib(n)}  {text}")
        else:
            small += 1
    if small:
        print(f"  {'':12}  and {small} below 1 MiB")


def report(d):
    def disk(title, fs):
        if fs["size"] is None:
            return
        how = [fs["type"] or "unknown file system"]
        how.append(f"compressed ({fs['compress']})" if fs["compress"] else "not compressed")
        if fs["data_profile"] == "DUP":
            how.append("stores all data twice (profile DUP): half of the disk is the second copy")
        print(f"{title} ({fs['path']})\n    {gib(fs['size']).strip()}, {gib(fs['free']).strip()} free; {', '.join(how)}")

    disk("The disk of the working folder", d["work"])
    disk("The disk of the source tree's folder", d["source"])

    def part(p):
        together = d["vm_folders"].get(p["name"])
        if together is not None and together < 0.95 * p["bytes"]:
            return f"{p['name']}  ({gib(together).strip()} together: its disk files share pieces)"
        return p["name"]

    print(f"\nThe working folder by part  ({gib(d['total']).strip()} in all)")
    rows((p["bytes"], part(p)) for p in d["parts"])

    print(f"\nThe build output ({d['out']})")
    rows((p["bytes"], f"target/product/{p['device']}" + (f"  (of {', '.join(p['products'])})" if p["products"] else ""))
         for p in d["products"])
    kinds = {"arm": "arm variants", "x86": "x86 variants",
             "common": "common variants (Java and the like: every product's)", "host": "host tools (every product's)",
             "other": "outside a variant folder"}
    rows((d["intermediates"][k], f"soong/.intermediates, {label}") for k, label in kinds.items())
    rows((n, f"analysis files of {product} (ninja files and the like)") for product, n in d["analysis"].items())
    rows([(d["out_rest"], "everything else (out/host, and what carries no product's name)")])

    print("\nDisk files of the VMs  (occupied / gives back at most / name)")
    for v in d["vm_disks"]:
        mark = "  stand-in" if v["stand_in"] else ""
        print(f"  {gib(v['allocated'])}  {gib(v['exclusive'])}  {v['path']}{mark}")
    if not d["vm_disks"]:
        print("  none")
    elif any(v["exclusive"] is None for v in d["vm_disks"]):
        print("  \"unknown\": btrfs did not say what a file shares with others; a copy can share all of it.")
    else:
        print("  A file gives back what it shares with no other file: a copy and its original give back"
              "\n  nothing one by one, and what the folder's line above says only together.")
    print("  A VM is running: its disk file is in use." if d["qemu_running"] else "  No VM is running.")

    c = d["ccache"]
    print(f"\nccache: {gib(c['bytes']).strip()}, limit {c['max_size'] or 'not set'}; "
          f"{gib(c['unused_30d_bytes']).strip()} of it not used for 30 days")

    print("\nOutside the working folder")
    print("  Docker, all of this PC's (other projects' images are among the reclaimable):\n"
          + "\n".join("    " + line for line in d["docker"].splitlines()) if d["docker"] else "  Docker: unknown")
    x = d["indexer"]
    if x:
        note = "it leaves the working folder out" if x["excludes_work"] else \
            "it indexes the working folder: every build makes it read the output and grow"
        print(f"  The desktop's file indexer (Baloo): index {gib(x['index_bytes']).strip()}; {note}."
              "\n    The index does not shrink by itself: `balooctl6 purge` starts it anew.")

    print("\nThese sizes are counted before compression and tell what is large, not what a removal"
          "\ngives back: note the free space before and after. A file with several names is counted once.")


def main():
    p = argparse.ArgumentParser(description="What the project's working folder holds. Reads only.")
    what = p.add_mutually_exclusive_group()
    what.add_argument("--json", action="store_true", help="the numbers as JSON, in bytes")
    what.add_argument("--paths", metavar="PRODUCT", help="list the files of one product in the build output")
    what.add_argument("--variants", choices=KINDS, help="list the folders of one kind in Soong's intermediates")
    what.add_argument("--hook", choices=("session-start", "session-end"),
                      help="for Claude Code's hooks: say that space is short, or say nothing")
    p.add_argument("--shared-folder", action="store_true", help="with --paths: list a product folder that another product uses too")
    p.add_argument("--print0", action="store_true", help="end each listed path with a NUL byte, for xargs -0")
    args = p.parse_args()
    if args.hook:
        hook(args.hook)
        return
    if args.paths is not None or args.variants:
        out = setting("AOSP_OUT")
        if args.paths is not None:
            listed = product_paths(out, args.paths, args.shared_folder)
        else:
            listed = [path for kind, path in variants(os.path.join(out, "soong/.intermediates")) if kind == args.variants]
        end = "\0" if args.print0 else "\n"
        sys.stdout.write("".join(path + end for path in sorted(listed)))
        return
    d = collect()
    if args.json:
        json.dump(d, sys.stdout, indent=1)
        print()
    else:
        report(d)


if __name__ == "__main__":
    main()
