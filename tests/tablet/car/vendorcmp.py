#!/usr/bin/env python3
# vendorcmp.py TABLET_OUT CAR_OUT OBJCOPY: every vendor file of the tablet's build is in the car's
# build with the same content, but
#   - the build's property, notice and build-flag files (names and dates of the build);
#   - the SELinux files: the car adds its rules; each context file keeps every tablet line;
#   - kernel modules built outside the kernel tree: the path to the kernel source is written into
#     them (absolute in one build, relative in the other); their code (.text) must be identical.
# One line per problem; exit code 1 when there is one.
import hashlib, os, subprocess, sys, tempfile
tab, car, objcopy = (os.path.join(sys.argv[1], "vendor"), os.path.join(sys.argv[2], "vendor"), sys.argv[3])
def digest(p):
    if os.path.islink(p):
        return "link:" + os.readlink(p)
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()
def text(p):
    with tempfile.NamedTemporaryFile() as t:
        subprocess.run([objcopy, "-O", "binary", "--only-section=.text", p, t.name], check=True)
        return open(t.name, "rb").read()
def lines(p):
    return {l for l in open(p, errors="replace").read().splitlines() if l.strip() and not l.startswith("#")}
BUILD = ("build.prop", "etc/NOTICE.xml.gz", "etc/build_flags.json")
problems = checked = 0
for d, _, fs in os.walk(tab):
    for f in fs:
        rel = os.path.relpath(os.path.join(d, f), tab)
        a, b = os.path.join(tab, rel), os.path.join(car, rel)
        if rel.endswith("build.prop") or rel in BUILD:
            continue
        checked += 1
        if not os.path.lexists(b):
            print("missing:", rel); problems += 1; continue
        if digest(a) == digest(b):
            continue
        if "/selinux/" in "/" + rel:
            if rel.endswith("_contexts"):
                lost = lines(a) - lines(b)
                if lost:
                    print(f"{rel}: {len(lost)} tablet lines missing"); problems += 1
            continue   # policy files: the car adds its rules (checked on the device by the boot)
        if rel.startswith("lib/modules/") and rel.endswith(".ko"):
            if text(a) != text(b):
                print(f"{rel}: code differs"); problems += 1
            continue
        print("different:", rel); problems += 1
print(f"{checked} vendor files compared, {problems} problems")
sys.exit(1 if problems else 0)
