#!/usr/bin/env bash
# Task 7: the vendor policy has what the permissive boot of 2026-11-29 showed missing. Reads only.
#  - ueventd may read the Wi-Fi MAC behind its firmware link (the kernel may not: neverallow)
#  - spi1.0's wakeup directory of 4a94000.spi is labelled sysfs_wakeup
#  - SurfaceFlinger still may NOT read vendor firmware (neverallow; ueventd loads it instead)
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
P="${1:-$AOSP_OUT/target/product/J606L}"
POL=$P/vendor/etc/selinux/precompiled_sepolicy
SA=$AOSP_OUT/host/linux-x86/bin/sepolicy-analyze
fail=0
allowed() { "$SA" "$POL" neverallow -n "neverallow $1;" 2>&1 | grep -q 'violated by allow'; }
allowed "ueventd mnt_vendor_file:file read" || { echo "FAIL: ueventd cannot read mnt_vendor_file (Wi-Fi MAC fallback)"; fail=$((fail+1)); }
allowed "ueventd vendor_firmware_file:lnk_file read" || { echo "FAIL: ueventd cannot follow firmware links"; fail=$((fail+1)); }
allowed "surfaceflinger vendor_firmware_file:file read" && { echo "FAIL: surfaceflinger may read vendor firmware"; fail=$((fail+1)); }
python3 -I -c 'import sys; d=open(sys.argv[1],"rb").read(); sys.exit(0 if b"/devices/platform/soc/4a94000.spi/spi_master/spi1/spi1.0/wakeup" in d else 1)' "$POL" || { echo "FAIL: no genfscon for 4a94000.spi spi1.0 wakeup"; fail=$((fail+1)); }
echo "failures: $fail"; exit $(( fail > 0 ))
