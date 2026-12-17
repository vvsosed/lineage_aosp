"""Task 7: every library that an ELF file of the tablet's vendor and odm partitions needs
(DT_NEEDED) must be where the vendor linker namespace looks (system/linkerconfig,
vendordefault.cc: odm/LIB, vendor/LIB, vendor/LIB/hw, vendor/LIB/egl; LIB = lib or lib64 by
the file's class) or be an LLNDK library of the system (system/etc/llndk.libraries.txt).
Only ARM and AArch64 files count: the Hexagon libraries (vendor/lib/rfsa, ...) are loaded by
the DSP. Found on 2026-11-29: libperfmgr.so,
needed by the power HAL, was built but never installed. Reads only.

  python3 -I test-vendor-needed.py [PRODUCT_OUT]
"""
import os
import subprocess
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(os.path.realpath(__file__)), "../../../scripts"))
from env_settings import setting  # noqa: E402

out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(setting("AOSP_OUT"), "target/product/J606L")
llndk = {l.strip() for l in open(os.path.join(out, "system/etc/llndk.libraries.txt")) if l.strip()}
roots = [os.path.join(out, p) for p in ("vendor", "odm")]


def elf_class(path):
    with open(path, "rb") as f:
        head = f.read(20)
    if len(head) < 20 or head[:4] != b"\x7fELF":
        return None
    machine = int.from_bytes(head[18:20], "little")
    if machine not in (40, 183):          # EM_ARM, EM_AARCH64
        return None
    return {1: "lib", 2: "lib64"}.get(head[4])


def search_dirs(cls):
    v, o = os.path.join(out, "vendor"), os.path.join(out, "odm")
    return [os.path.join(o, cls), os.path.join(v, cls), os.path.join(v, cls, "hw"),
            os.path.join(v, cls, "egl")]


def needed(path):
    r = subprocess.run(["readelf", "-d", "-W", path], capture_output=True, text=True)
    return [l.split("[", 1)[1].split("]", 1)[0] for l in r.stdout.splitlines() if "(NEEDED)" in l]


missing, checked = [], 0
for root in roots:
    for d, _, files in os.walk(root):
        for name in files:
            p = os.path.join(d, name)
            if os.path.islink(p) or not os.path.isfile(p):
                continue
            cls = elf_class(p)
            if cls is None:
                continue
            checked += 1
            for lib in needed(p):
                if lib in llndk:
                    continue
                if any(os.path.exists(os.path.join(d2, lib)) for d2 in search_dirs(cls)):
                    continue
                missing.append((os.path.relpath(p, out), lib))

for f, lib in missing:
    print(f"MISSING {lib}  (needed by {f})")
print(f"ELF files checked: {checked}; missing libraries: {len(missing)}")
sys.exit(1 if missing else 0)
