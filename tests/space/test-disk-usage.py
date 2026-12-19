#!/usr/bin/env python3
"""scripts/disk-usage.py against a made-up working folder and stand-in btrfs, docker and pgrep.

What a size count gets wrong by itself, and the script must not: a file with many names is
counted once, a disk file with holes by what it occupies, and what a disk file would give back
is what it shares with no other file (btrfs's "exclusive"), not its size.

    tests/space/test-disk-usage.py      (exit code = failures)
"""
import json
import os
import subprocess
import sys
import tempfile
import time

sys.dont_write_bytecode = True
repo = os.path.dirname(os.path.dirname(os.path.dirname(os.path.realpath(__file__))))
script = os.path.join(repo, "scripts", "disk-usage.py")
MIB = 1 << 20
fails = 0


def check(ok, text):
    global fails
    if not ok:
        fails += 1
        print("FAIL " + text)


def near(got, want_mib):
    """Sizes are whole blocks: allow a block or two of the file system's own."""
    return got is not None and abs(got - want_mib * MIB) <= 64 * 1024


def put(path, mib, apparent_mib=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(os.urandom(mib * MIB))
        if apparent_mib:
            f.truncate(apparent_mib * MIB)


def note(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


with tempfile.TemporaryDirectory() as w:
    work, home, tools = (os.path.join(w, d) for d in ("work", "home", "bin"))
    out = os.path.join(work, "out")
    # A product folder whose update package has six names (bacon.mk's "ln -f" leaves them).
    put(f"{out}/target/product/devA/system.img", 1)
    put(f"{out}/target/product/devA/pkg.zip", 2)
    for i in range(5):
        os.link(f"{out}/target/product/devA/pkg.zip", f"{out}/target/product/devA/pkg.zip_{i}")
    put(f"{out}/target/product/devB/system.img", 3)
    put(f"{out}/target/product/devC/system.img", 1)
    put(f"{out}/host/tool", 1)                           # belongs to no product
    # Soong's intermediates, by the kind of variant folder.
    inter = f"{out}/soong/.intermediates"
    put(f"{inter}/a/mod/android_arm64_armv8-2a/f", 1)
    put(f"{inter}/a/mod/android_vendor_arm_armv8-2a/f", 1)
    put(f"{inter}/a/mod/android_x86_64_silvermont/f", 3)
    put(f"{inter}/b/lib/android_common/f", 4)
    put(f"{inter}/b/lib/linux_glibc_x86_64/f", 5)
    put(f"{inter}/b/lib/android_recovery_common/f", 1)
    # A source folder named "android" is no variant: the variants of its modules are below it.
    put(f"{inter}/c/android/mod/android_arm64_armv8-a/f", 1)
    put(f"{inter}/d/gen/android/pkg/f", 1)
    # arm code for an x86 device (the native bridge) goes with the x86 products.
    put(f"{inter}/a/mod/android_native_bridge_arm64_armv8-a/f", 1)
    # Analysis files, named after the product.
    put(f"{out}/soong/build.aosp_devA.1.ninja", 1)
    put(f"{out}/soong/raw-aosp_devA/x", 1)
    put(f"{out}/build-lineage_devB_car.ninja", 2)
    put(f"{out}/soong/build.lineage_devA.ninja", 1)      # the kernel stage's product of the same device
    # Which product folder is a product's: the build's own files say it, not the product's name.
    note(f"{out}/soong/soong.aosp_devA.variables", '{"DeviceName": "devA"}')
    note(f"{out}/target/product/devA/build_fingerprint-lineage_devA.txt", "x")
    note(f"{out}/soong/soong.lineage_devB.variables", '{"DeviceName": "devB"}')
    note(f"{out}/soong/soong.aosp_wrap.variables", '{"DeviceName": "devC"}')
    # A VM folder: the disk has holes; btrfs (the stand-in below) knows what is shared.
    put(f"{work}/vm-x/disk.img", 1, apparent_mib=64)
    put(f"{work}/vm-x/disk-at-1.img", 1, apparent_mib=64)
    put(f"{work}/vm-x/note.txt", 1)
    # ccache: one file used today, one two months ago.
    put(f"{work}/ccache/0/new", 1)
    put(f"{work}/ccache/0/old", 2)
    old = time.time() - 60 * 86400
    os.utime(f"{work}/ccache/0/old", (old, old))
    with open(f"{work}/ccache/ccache.conf", "w") as f:
        f.write("max_size = 5G\n")
    put(f"{work}/logs/a.log", 1)
    # The file indexer's index, which does not exclude the working folder.
    put(f"{home}/.local/share/baloo/index", 2)
    os.makedirs(f"{home}/.config")
    with open(f"{home}/.config/baloofilerc", "w") as f:
        f.write("[General]\nexclude folders[$e]=$HOME/elsewhere/\n")

    os.makedirs(tools)
    stand_ins = {
        "btrfs": """#!/usr/bin/env bash
case "$1 $2" in
    "filesystem df") printf 'Data, DUP: total=10.00GiB, used=9.00GiB\\nMetadata, DUP: total=1.00GiB, used=0.50GiB\\n' ;;
    "filesystem du") shift 2; echo "     Total   Exclusive  Set shared  Filename"
        for f in "$@"; do case "$f" in
            */disk.img) echo "1048576 0 1048576 $f" ;;
            */disk-at-1.img) echo "1048576 524288 524288 $f" ;;
            */vm-x) echo "2097152 524288 1048576 $f" ;;
        esac; done ;;
    *) echo "unexpected: $*" >&2; exit 9 ;;
esac
""",
        "docker": """#!/usr/bin/env bash
[[ "$1 $2" == "system df" ]] || { echo "unexpected: $*" >&2; exit 9; }
printf 'TYPE   TOTAL  ACTIVE  SIZE  RECLAIMABLE\\nImages 3 1 13.57GB 4.796GB (35%%)\\n'
""",
        "pgrep": "#!/usr/bin/env bash\nexit 1\n",
    }
    for name, text in stand_ins.items():
        with open(os.path.join(tools, name), "w") as f:
            f.write(text)
        os.chmod(os.path.join(tools, name), 0o755)

    # Every folder that the script asks env.sh for is named here: a setting that is left out
    # comes from this PC's local.env, and AOSP_OUT there is the real build output.
    env = dict(os.environ, HOME=home, AOSP_WORK=work, AOSP_OUT=out, AOSP_ROOT=os.path.join(w, "src"),
               PATH=tools + os.pathsep + os.environ["PATH"])
    r = subprocess.run([sys.executable, "-I", script, "--json"], env=env, text=True,
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    check(r.returncode == 0, f"exit {r.returncode}: {r.stderr.strip()[-300:]}")
    try:
        d = json.loads(r.stdout)
    except ValueError:
        d = {}
        check(False, "--json prints no JSON: " + r.stdout[:200])

    if d:
        parts = {p["name"]: p["bytes"] for p in d["parts"]}
        products = {p["device"]: p["bytes"] for p in d["products"]}
        check(near(products.get("devA"), 3), f"devA: six names of one package counted once, 3 MiB: {products.get('devA')}")
        check(near(products.get("devB"), 3), f"devB 3 MiB: {products.get('devB')}")
        check(near(products.get("devC"), 1), f"devC 1 MiB: {products.get('devC')}")
        users = {p["device"]: p.get("products") for p in d["products"]}
        check(users == {"devA": ["aosp_devA", "lineage_devA"], "devB": ["lineage_devB"], "devC": ["aosp_wrap"]},
              f"which products use each product folder: {users}")
        check(d.get("total") == sum(parts.values()), f"the working folder in all: {d.get('total')}")
        check(near(parts.get("out"), 7 + 18 + 5 + 1), f"out 31 MiB: {parts.get('out')}")
        check(near(d.get("out_rest"), 1), f"what of the output belongs to no line above, 1 MiB: {d.get('out_rest')}")
        check(d.get("vm_folders") == {"vm-x": 524288 + 1048576}, f"a VM folder with its shared pieces once: {d.get('vm_folders')}")
        check(near(parts.get("vm-x"), 3), f"vm-x by what it occupies, 3 MiB, not 129: {parts.get('vm-x')}")
        check(d["parts"][0]["name"] == "out", f"largest part first: {[p['name'] for p in d['parts']]}")
        i = d["intermediates"]
        check(near(i.get("arm"), 3) and near(i.get("x86"), 4) and near(i.get("common"), 5) and near(i.get("host"), 5)
              and near(i.get("other"), 1), f"intermediates arm 3, x86 4, common 5, host 5, other 1 MiB: {i}")
        a = d["analysis"]
        check(near(a.get("aosp_devA"), 2) and near(a.get("lineage_devB_car"), 2), f"analysis files by product: {a}")
        disks = {os.path.basename(v["path"]): v for v in d["vm_disks"]}
        check(set(disks) == {"disk.img", "disk-at-1.img"}, f"disk files of the VM folder: {sorted(disks)}")
        if set(disks) == {"disk.img", "disk-at-1.img"}:
            check(disks["disk.img"]["exclusive"] == 0 and disks["disk-at-1.img"]["exclusive"] == 524288,
                  f"exclusive sizes from btrfs: {disks}")
            check(disks["disk-at-1.img"]["stand_in"] and not disks["disk.img"]["stand_in"], f"which is a stand-in: {disks}")
            check(disks["disk.img"]["apparent"] == 64 * MIB and near(disks["disk.img"]["allocated"], 1), f"holes: {disks['disk.img']}")
        c = d["ccache"]
        check(near(c.get("bytes"), 3) and near(c.get("unused_30d_bytes"), 2) and c.get("max_size") == "5G", f"ccache: {c}")
        check(d["work"]["data_profile"] == "DUP", f"data profile: {d['work']}")
        check(d["qemu_running"] is False, f"no VM runs: {d['qemu_running']}")
        check("13.57GB" in (d["docker"] or ""), f"docker: {d['docker']}")
        x = d["indexer"]
        check(x and x["index_bytes"] == 2 * MIB and x["excludes_work"] is False, f"indexer: {x}")

    # Which folders the file indexer leaves out: an empty list leaves out nothing, wherever the
    # script is started from, and a list that names the working folder or one above it does.
    def excludes(value, cwd):
        note(f"{home}/.config/baloofilerc", f"[General]\nexclude folders[$e]={value}\n")
        r = subprocess.run([sys.executable, "-I", script, "--json"], env=env, cwd=cwd, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        try:
            return json.loads(r.stdout)["indexer"]["excludes_work"]
        except (ValueError, KeyError, TypeError):
            return f"no answer: {r.stderr.strip()[-200:]}"

    for value, cwd, want in (("", w, False), ("$HOME/elsewhere/,", w, False), ("relative/folder", w, False),
                             (f"$HOME/elsewhere/,{work}/", repo, True), (w, repo, True)):
        got = excludes(value, cwd)
        check(got is want, f"indexer with 'exclude folders={value}', started in {'a folder above the working folder' if cwd == w else 'the repository'}: {got}, want {want}")
    note(f"{home}/.config/baloofilerc", "[General]\nexclude folders[$e]=$HOME/elsewhere/\n")

    # The report for a person: the same numbers, and what a size alone does not say.
    r = subprocess.run([sys.executable, "-I", script], env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    check(r.returncode == 0, f"text report: exit {r.returncode}: {r.stderr.strip()[-300:]}")
    t = r.stdout
    for word in ("devA", "disk-at-1.img", "stand-in", "ccache", "twice", "before compression", "indexes the working folder",
                 "does not shrink", "at most", "together"):
        check(word in t, f"the report does not say '{word}'")
    check("analysis files of aosp_wrap" not in t, "the report has a line for a product whose analysis files are one small text file")
    check(any("target/product/devA" in line and "lineage_devA" in line for line in t.splitlines()),
          "the report does not say which products use a product folder")
    check(d and f"{d.get('total', 0) / MIB:.0f} MiB in all" in t, "the report does not say what the working folder holds in all")
    check("Traceback" not in r.stderr, "the report ends with a traceback")

    # The files of one product, by its exact name: "lineage_devB" is not "lineage_devB_car".
    def listed(*options):
        r = subprocess.run([sys.executable, "-I", script, *options], env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        return r.returncode, sorted(os.path.relpath(x, out) for x in r.stdout.split("\n") if x), r.stderr

    own = ["soong/build.aosp_devA.1.ninja", "soong/raw-aosp_devA", "soong/soong.aosp_devA.variables"]
    code, paths, err = listed("--paths", "aosp_devA")
    check(code == 0 and paths == own, f"--paths aosp_devA lists a product folder that another product uses too: {code} {paths}")
    check("lineage_devA" in err and "target/product/devA" in err and "--shared-folder" in err,
          f"--paths aosp_devA does not say which folder it left out, for whom, and how to list it: {err}")
    code, paths, err = listed("--paths", "aosp_devA", "--shared-folder")
    check(code == 0 and paths == own + ["target/product/devA"], f"--paths aosp_devA --shared-folder: {code} {paths}")
    code, paths, err = listed("--paths", "lineage_devB")
    check(code == 0 and paths == ["soong/soong.lineage_devB.variables", "target/product/devB"],
          f"--paths lineage_devB takes the car product's files: {code} {paths}")
    code, paths, err = listed("--paths", "aosp_wrap")
    check(code == 0 and paths == ["soong/soong.aosp_wrap.variables", "target/product/devC"],
          f"--paths aosp_wrap: its device is devC, by its variables file: {code} {paths}")
    code, paths, err = listed("--paths", "aosp_devC")
    check(code != 0 and not paths, f"--paths aosp_devC guesses a product folder from the name: {code} {paths}")
    for name in ("", "devA", "lineage_devB extra"):          # an unset variable in a command line; a device's name
        r = subprocess.run([sys.executable, "-I", script, "--paths", name], env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        check(r.returncode != 0 and r.stdout == "", f"--paths {name!r} is no product's name: exit {r.returncode}, printed {r.stdout[:80]!r}")
    code, paths, err = listed("--paths", "aosp_devA", "--variants", "arm")
    check(code != 0 and not paths, f"--paths with --variants: {code} {paths}")
    code, paths, err = listed("--paths", "lineage_devB_car")
    check(code == 0 and paths == ["build-lineage_devB_car.ninja"], f"--paths lineage_devB_car: {code} {paths}")
    code, paths, err = listed("--paths", "lineage_devZ")
    check(code != 0 and not paths and "aosp_devA" in err, f"--paths of a product without files: {code} {paths} {err}")
    code, paths, err = listed("--variants", "arm")
    check(code == 0 and paths == ["soong/.intermediates/a/mod/android_arm64_armv8-2a", "soong/.intermediates/a/mod/android_vendor_arm_armv8-2a",
                                  "soong/.intermediates/c/android/mod/android_arm64_armv8-a"], f"--variants arm: {code} {paths}")
    code, paths, err = listed("--variants", "common")
    check(code == 0 and paths == ["soong/.intermediates/b/lib/android_common", "soong/.intermediates/b/lib/android_recovery_common"],
          f"--variants common: {code} {paths}")
    code, paths, err = listed("--variants", "x86")
    check(code == 0 and paths == ["soong/.intermediates/a/mod/android_native_bridge_arm64_armv8-a", "soong/.intermediates/a/mod/android_x86_64_silvermont"],
          f"--variants x86: {code} {paths}")
    r = subprocess.run([sys.executable, "-I", script, "--variants", "arm", "--print0"], env=env, stdout=subprocess.PIPE)
    check(r.stdout.count(b"\0") == 3 and b"\n" not in r.stdout, f"--print0: {r.stdout[:120]}")
    code, paths, err = listed("--variants", "everything")
    check(code != 0, "--variants takes any word")

    # The session hooks: one look at the free space and no walk, silent above the mark. At the
    # start they hand the model a line of context, at the end the desktop gets a notification.
    with open(os.path.join(tools, "notify-send"), "w") as f:
        f.write('#!/usr/bin/env bash\nprintf "%s\\n" "$@" > "$NOTIFIED"\n')
    os.chmod(os.path.join(tools, "notify-send"), 0o755)
    notified = os.path.join(w, "notified.txt")

    def hook(event, mark, **more):
        if os.path.exists(notified):
            os.remove(notified)
        r = subprocess.run([sys.executable, "-I", script, "--hook", event], text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           stdin=subprocess.DEVNULL, env=dict(env, AOSP_FREE_WARN_GIB=mark, NOTIFIED=notified, **more))
        said = open(notified).read() if os.path.exists(notified) else ""
        return r.returncode, r.stdout, said, r.stderr

    code, printed, said, err = hook("session-start", "1000000")
    try:
        context = json.loads(printed)["hookSpecificOutput"]
    except (ValueError, KeyError):
        context = {}
    text = context.get("additionalContext", "")
    check(code == 0 and context.get("hookEventName") == "SessionStart" and work in text and "GiB free" in text and "cleanup" in text
          and not said, f"session start below the mark: {code} {printed!r} {said!r} {err[-200:]}")
    code, printed, said, err = hook("session-start", "0")
    check(code == 0 and printed == "" and not said, f"session start above the mark is not silent: {code} {printed!r} {said!r}")
    code, printed, said, err = hook("session-end", "1000000")
    check(code == 0 and printed == "" and "GiB free" in said and "/cleanup" in said,
          f"session end below the mark: {code} {printed!r} {said!r} {err[-200:]}")
    code, printed, said, err = hook("session-end", "0")
    check(code == 0 and printed == "" and not said, f"session end above the mark is not silent: {code} {printed!r} {said!r}")
    for event in ("session-start", "session-end"):
        code, printed, said, err = hook(event, "1000000", AOSP_WORK=os.path.join(w, "no-such-folder"))
        check(code == 0 and printed == "" and not said, f"{event} on a PC without the working folder: {code} {printed!r} {said!r}")
    code, printed, said, err = hook("session-end", "forty")
    check(code == 0 and "Traceback" not in err, f"a mark that is no number: {code} {err[-200:]}")
    check(os.path.exists(f"{work}/vm-x/disk-at-1.img") and os.path.exists(f"{work}/ccache/0/old"), "a hook removed files")

    # Nothing changes: no option deletes, and the folder is as it was.
    r = subprocess.run([sys.executable, "-I", script, "--delete"], env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    check(r.returncode != 0, "an unknown option is accepted")
    check(os.path.exists(f"{work}/vm-x/disk-at-1.img") and os.path.exists(f"{work}/ccache/0/old"), "files are gone")

    # Without btrfs, docker or a ccache folder the report still comes, with "unknown".
    empty = os.path.join(w, "empty")
    os.makedirs(os.path.join(empty, "out"))
    nobin = os.path.join(w, "nobin")
    os.makedirs(nobin)
    for name in ("btrfs", "docker"):
        with open(os.path.join(nobin, name), "w") as f:
            f.write("#!/usr/bin/env bash\nexit 127\n")
        os.chmod(os.path.join(nobin, name), 0o755)
    env2 = dict(env, AOSP_WORK=empty, AOSP_OUT=os.path.join(empty, "out"), PATH=nobin + os.pathsep + os.environ["PATH"])
    r = subprocess.run([sys.executable, "-I", script], env=env2, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    check(r.returncode == 0 and "Traceback" not in r.stderr, f"a nearly empty folder without btrfs: exit {r.returncode}: {r.stderr.strip()[-200:]}")

print(f"failures: {fails}")
sys.exit(fails)
