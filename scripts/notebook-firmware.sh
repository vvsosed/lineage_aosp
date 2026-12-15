#!/usr/bin/env bash
# Notebook (TM1709): copy the firmware files that the LineageOS tree does not carry from
# this PC's linux-firmware packages into device/x86_64_pc/tm1709/firmware/. Runs on the host.
#
#   scripts/notebook-firmware.sh            copy the files (safe to re-run)
#   scripts/notebook-firmware.sh --check    only report what is present
#
# Files (see device/x86_64_pc/tm1709/firmware/Android.bp):
#   rtl_bt/rtl8821c_fw.bin, rtl_bt/rtl8821c_config.bin   Bluetooth of the RTL8821CE
#   i915/kbl_dmc_ver1_04.bin                             display power management, UHD 620
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$here/scripts/env.sh"

src="${FIRMWARE_SRC:-/usr/lib/firmware}"
lic="${FIRMWARE_LICENSES:-/usr/share/licenses}"
dst="$here/device/x86_64_pc/tm1709/firmware"
files=(
    rtl_bt/rtl8821c_fw.bin
    rtl_bt/rtl8821c_config.bin
    i915/kbl_dmc_ver1_04.bin
)
licenses=(
    linux-firmware-realtek/LICENCE.rtlwifi_firmware.txt
    linux-firmware-intel/LICENSE.i915
)

if [[ "${1:-}" == "--check" ]]; then
    missing=0
    for f in "${files[@]}"; do
        if [[ -s "$dst/$f" ]]; then
            printf '%-32s %8s bytes\n' "$f" "$(stat -c %s "$dst/$f")"
        else
            printf '%-32s MISSING\n' "$f"; missing=1
        fi
    done
    exit "$missing"
fi

for f in "${files[@]}"; do
    mkdir -p "$dst/$(dirname "$f")"
    if [[ -f "$src/$f" ]]; then
        install -m 0644 "$src/$f" "$dst/$f"
    elif [[ -f "$src/$f.zst" ]]; then
        zstd -d -q -f "$src/$f.zst" -o "$dst/$f"
        chmod 0644 "$dst/$f"
    elif [[ -f "$src/$f.xz" ]]; then
        xz -d -c "$src/$f.xz" > "$dst/$f"
    else
        die "$f not found under $src (install the linux-firmware packages for Realtek and Intel)"
    fi
    [[ -s "$dst/$f" ]] || die "$dst/$f is empty"
    printf '%-32s %8s bytes\n' "$f" "$(stat -c %s "$dst/$f")"
done

for l in "${licenses[@]}"; do
    if [[ -f "$lic/$l" ]]; then
        install -m 0644 "$lic/$l" "$dst/$(basename "$l")"
    else
        echo "WARNING: licence file $lic/$l not found" >&2
    fi
done
echo "firmware files are in $dst"
