#!/usr/bin/env python3
"""Does the built x86_64 PC image hold what an Intel NUC needs? Reads the build output only.

For every wired and wireless network chip and GPU of the NUCs (PCI identifiers below): a kernel
module of the image claims it, the module gets loaded, and the firmware it asks for is in the
image. Android loads no module because its hardware is there, and a missing firmware file shows
only on the machine itself, so this is all that can be checked without one.

    tests/image/test-intel-pc-image.py [PRODUCT_OUT]     (exit code = failures; default: tm1709_car)
"""
import fnmatch
import os
import re
import subprocess
import sys

sys.dont_write_bytecode = True
repo = os.path.dirname(os.path.dirname(os.path.dirname(os.path.realpath(__file__))))
sys.path.insert(0, os.path.join(repo, "scripts"))
from env_settings import setting  # noqa: E402

out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(setting("AOSP_OUT"), "target/product/tm1709_car")
FW = os.path.join(out, "vendor/firmware")
MODULES = os.path.join(out, "vendor_dlkm/lib/modules")
fails = 0


def check(ok, text):
    global fails
    if not ok:
        fails += 1
        print("FAIL " + text)


# PCI device: (module, what it is, firmware files). Device numbers are Intel's (vendor 8086).
JF46, HR77 = "iwlwifi-9000-pu-b0-jf-b0-46.ucode", "iwlwifi-QuZ-a0-hr-b0-77.ucode"
# On processors from the 12th generation on, Bluetooth's file is named after both halves: the
# controller in the processor's chipset (0040, 1040; 0180: Core Ultra) and the radio on the card
# (0041: AX211; the others: AX101, AX201, AX203, 9462, 9560).
RADIOS = ("0041", "1020", "1050", "2120", "4150")
GF89 = ["iwlwifi-so-a0-gf-a0-89.ucode", "iwlwifi-so-a0-gf-a0.pnvm"]
SMALL = ["iwlwifi-so-a0-hr-b0-89.ucode", "iwlwifi-so-a0-jf-b0-77.ucode"]
BT = "intel/ibt-"


def bt(*names):
    return [BT + n + e for n in names for e in (".sfi", ".ddc")]


CHIPS = {
    "15A3": ("e1000e", "I218-V, 5th generation", []),
    "1570": ("e1000e", "I219-V, 6th", []),
    "15D8": ("e1000e", "I219-V, 7th", []),
    "15BE": ("e1000e", "I219-V, 8th", []),
    "0D4F": ("e1000e", "I219-V, 10th", []),
    "1533": ("igb", "I210", []),
    "1539": ("igb", "I211", []),
    "15F3": ("igc", "I225-V, 11th", []),
    "125C": ("igc", "I226-V, 12th to 14th", []),
    "095A": ("iwlwifi", "Wi-Fi 7265", ["iwlwifi-7265-17.ucode", "iwlwifi-7265D-29.ucode",
                                       BT + "hw-37.8.10-fw-22.50.19.14.f.bseq"]),
    "3165": ("iwlwifi", "Wi-Fi 3165", ["iwlwifi-7265D-29.ucode"]),
    "24FB": ("iwlwifi", "Wi-Fi 3168", ["iwlwifi-3168-29.ucode"]),
    "24F3": ("iwlwifi", "Wi-Fi 8260", ["iwlwifi-8000C-36.ucode"] + bt("11-5")),
    "24FD": ("iwlwifi", "Wi-Fi 8265", ["iwlwifi-8265-36.ucode"] + bt("12-16")),
    "2526": ("iwlwifi", "Wi-Fi 9260", ["iwlwifi-9260-th-b0-jf-b0-46.ucode"] + bt("18-16-1")),
    "31DC": ("iwlwifi", "Wi-Fi 9462, Gemini Lake", [JF46] + bt("17-16-1")),
    "9DF0": ("iwlwifi", "Wi-Fi 9560, 8th", [JF46] + bt("17-16-1")),
    "02F0": ("iwlwifi", "AX201, 10th", [HR77, "iwlwifi-QuZ-a0-jf-b0-77.ucode"] + bt("19-0-4", "19-0-0")),
    "A0F0": ("iwlwifi", "AX201, 11th", [HR77, "iwlwifi-Qu-c0-hr-b0-77.ucode"] + bt("19-32-4", "19-32-0")),
    "2723": ("iwlwifi", "AX200", ["iwlwifi-cc-a0-77.ucode"] + bt("20-1-3")),
    "2725": ("iwlwifi", "AX210", ["iwlwifi-ty-a0-gf-a0-89.ucode", "iwlwifi-ty-a0-gf-a0.pnvm"] + bt("0041-0041")),
    "51F0": ("iwlwifi", "AX211 or smaller, 12th", GF89 + SMALL + bt(*("0040-" + r for r in RADIOS))),
    "51F1": ("iwlwifi", "AX211 or smaller, 13th", GF89 + SMALL + bt(*("1040-" + r for r in RADIOS))),
    "54F0": ("iwlwifi", "AX101 or AX211, N processors", GF89 + SMALL
             + bt(*(c + r for c in ("0040-", "1040-") for r in RADIOS))),
    "7E40": ("iwlwifi", "AX211 or smaller, Core Ultra", ["iwlwifi-ma-b0-gf-a0-89.ucode", "iwlwifi-ma-b0-gf-a0.pnvm",
             "iwlwifi-ma-b0-hr-b0-89.ucode"] + bt("0180-0041", "0180-1050", "0180-4150")),
    "272B": ("iwlwifi", "BE200", ["iwlwifi-gl-c0-fm-c0-101.ucode", "iwlwifi-gl-c0-fm-c0.pnvm"] + bt("0291-0291")),
    "1616": ("i915", "graphics, 5th", []),
    "22B1": ("i915", "graphics, Braswell", []),
    "1926": ("i915", "graphics, 6th", ["i915/skl_dmc_ver1_27.bin"]),
    "5A84": ("i915", "graphics, Apollo Lake", ["i915/bxt_dmc_ver1_07.bin"]),
    "5926": ("i915", "graphics, 7th", ["i915/kbl_dmc_ver1_04.bin"]),
    "3185": ("i915", "graphics, Gemini Lake", ["i915/glk_dmc_ver1_04.bin"]),
    "3EA5": ("i915", "graphics, 8th", ["i915/kbl_dmc_ver1_04.bin"]),
    "9BCA": ("i915", "graphics, 10th", ["i915/kbl_dmc_ver1_04.bin"]),
    "4E61": ("i915", "graphics, Jasper Lake", ["i915/icl_dmc_ver1_09.bin"]),
    "9A49": ("i915", "graphics, 11th", ["i915/tgl_dmc_ver2_12.bin"]),
    "46A6": ("i915", "graphics, 12th", ["i915/adlp_dmc.bin", "i915/adlp_guc_70.bin", "i915/tgl_huc.bin"]),
    "A7A0": ("i915", "graphics, 13th", ["i915/adlp_dmc.bin", "i915/adlp_guc_70.bin"]),
    "7D55": ("i915", "graphics, Core Ultra", ["i915/mtl_dmc.bin", "i915/mtl_guc_70.bin", "i915/mtl_gsc_1.bin"]),
}


def modinfo(module, field):
    r = subprocess.run(["modinfo", "-F", field, os.path.join(MODULES, module + ".ko")],
                       capture_output=True, text=True)
    return r.stdout.split()


if not os.path.isdir(MODULES):
    print(f"no build output in {out}")
    sys.exit(1)
load = open(os.path.join(MODULES, "modules.load")).read().split()
aliases = {m: modinfo(m, "alias") for m in {c[0] for c in CHIPS.values()}}
for number, (module, name, files) in CHIPS.items():
    claims = [a for a in aliases[module] if fnmatch.fnmatchcase(f"pci:v00008086d0000{number}", a.split("sv")[0])]
    check(claims, f"{name}: {module} does not claim 8086:{number}")
    for f in files:
        path = os.path.join(FW, f)
        check(os.path.isfile(path) and os.path.getsize(path) > 0, f"{name}: no firmware file {f}")

# i915 is loaded by init with the menu's androidboot.gpu=intel, everything else by this list.
names = [os.path.basename(m) for m in load]
USB_NETWORK = ("r8152", "ax88179_178a", "asix")
for m in ("e1000e", "igb", "igc", "iwlwifi", "iwlmvm", "iwlmld", "btusb") + USB_NETWORK:
    check(os.path.isfile(os.path.join(MODULES, m + ".ko")), f"{m}.ko is not in the image")
    check(m + ".ko" in names, f"{m}.ko is not loaded")
# What these modules need must be in the image too, or loading them fails.
for m in ("e1000e", "igb", "igc", "iwlwifi", "iwlmvm", "iwlmld", "i915") + USB_NETWORK:
    for dep in ",".join(modinfo(m, "depends")).split(","):
        check(not dep or os.path.isfile(os.path.join(MODULES, dep.replace("-", "_") + ".ko"))
              or os.path.isfile(os.path.join(MODULES, dep.replace("_", "-") + ".ko")),
              f"{m}.ko needs {dep}, which is not in the image")
# GRUB passes the name of the Vulkan driver by the GPU's number: Mesa's "intel" refuses every GPU
# older than generation 9 (Skylake). Its pattern against the kernel's list of all Intel GPUs.
with open(os.path.join(repo, "device/x86_64_pc/tm1709/bootmgr/grub/grub-boot.cfg")) as f:
    old_gpu = re.search(r"regexp '(.*)' \"\$tm1709_gpu\"", f.read()).group(1)
with open(os.path.join(setting("AOSP_SRC"), "kernel/virt/virtio/include/drm/intel/pciids.h")) as f:
    lists = re.findall(r"#define INTEL_(\w+?)_IDS\(MACRO__.*?\n((?:.*\\\n)*.*\n)", f.read())
old, new = set(), set()
for name, body in lists:
    family = name.split("_")[0]
    if family in ("HSW", "VLV", "BDW", "CHV"):
        old |= set(re.findall(r"MACRO__\(0x([0-9A-Fa-f]{4})", body))
    elif family in ("SKL", "BXT", "GLK", "KBL", "AML", "CML", "CFL", "WHL", "ICL", "EHL", "JSL", "TGL", "RKL",
                    "ADLS", "ADLP", "ADLN", "RPLS", "RPLU", "RPLP", "ARL", "MTL", "LNL", "PTL"):
        new |= set(re.findall(r"MACRO__\(0x([0-9A-Fa-f]{4})", body))
check(len(old) > 50 and len(new) > 150, f"GPU lists of the kernel not understood: {len(old)} old, {len(new)} new")
for number in sorted(old | new):
    # As GRUB's setpci prints register 0: device and vendor as one number, no leading zeros.
    seen = bool(re.search(old_gpu, f"{int(number + '8086', 16):x}"))
    check(seen == (number in old), f"GRUB takes GPU {number} for {'older' if seen else 'newer'} than it is")
for f in modinfo("r8152", "firmware"):
    check(os.path.isfile(os.path.join(FW, f)), f"r8152: no firmware file {f}")
# Links of external/linux-firmware that lead nowhere
for root, _dirs, files in os.walk(FW):
    for f in files:
        check(os.path.exists(os.path.join(root, f)), f"dangling link {os.path.relpath(os.path.join(root, f), FW)}")
print(f"{len(CHIPS)} chips, failures: {fails}")
sys.exit(min(fails, 125))
