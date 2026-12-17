#!/usr/bin/env bash
# The x86_64 PC image: copy the firmware files that the LineageOS tree does not carry from this
# PC's linux-firmware packages into this repository. Runs on the host.
#
#   scripts/notebook-firmware.sh            copy the files (safe to re-run)
#   scripts/notebook-firmware.sh --check    only report what is present
#
# Two folders, each with an Android.bp that names the files and a README.md:
#   device/x86_64_pc/tm1709/firmware/     the notebook: Bluetooth, display power management
#   device/x86_64_pc/intel_pc/firmware/   Intel NUCs: Wi-Fi, Bluetooth, display power management
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$here/scripts/env.sh"

src="${FIRMWARE_SRC:-/usr/lib/firmware}"
lic="${FIRMWARE_LICENSES:-/usr/share/licenses}"
missing=0 check=0
case "${1:-}" in
    "") ;;
    --check) check=1 ;;
    -h|--help) sed -n '2,10p' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) die "unknown option: $1" ;;
esac

# The files of a folder are the srcs of its Android.bp, so there is one list, not two.
folder() {   # FOLDER LICENCE...
    local dst="$here/device/x86_64_pc/$1/firmware" f l files; shift
    mapfile -t files < <(awk '/srcs: \[/ { on = 1; next } /\]/ { on = 0 } on' "$dst/Android.bp" | tr -d ' ",')
    (( ${#files[@]} )) || die "no srcs in $dst/Android.bp"
    for f in "${files[@]}"; do
        if (( ! check )); then
            mkdir -p "$dst/$(dirname "$f")"
            if [[ -f "$src/$f" ]]; then
                install -m 0644 "$src/$f" "$dst/$f"
            elif [[ -f "$src/$f.zst" ]]; then      # -f: many of these are links, which zstd refuses
                zstd -d -q -f "$src/$f.zst" -o "$dst/$f"
                chmod 0644 "$dst/$f"
            elif [[ -f "$src/$f.xz" ]]; then
                xz -d -c "$src/$f.xz" > "$dst/$f"
            else
                die "$f not found under $src (install the linux-firmware packages for Realtek and Intel)"
            fi
            [[ -s "$dst/$f" ]] || die "$dst/$f is empty"
        fi
        if [[ -s "$dst/$f" ]]; then
            printf '%-48s %8s bytes\n' "$f" "$(stat -c %s "$dst/$f")"
        else
            printf '%-48s MISSING\n' "$f"; missing=1
        fi
    done
    if (( check )); then return; fi
    for l in "$@"; do
        if [[ -f "$lic/$l" ]]; then
            install -m 0644 "$lic/$l" "$dst/$(basename "$l")"
        else
            echo "WARNING: licence file $lic/$l not found" >&2
        fi
    done
    echo "firmware files are in $dst"
}

folder tm1709   linux-firmware-realtek/LICENCE.rtlwifi_firmware.txt linux-firmware-intel/LICENSE.i915
folder intel_pc linux-firmware-intel/LICENCE.iwlwifi_firmware linux-firmware-intel/LICENCE.ibt_firmware \
                linux-firmware-intel/LICENSE.i915
exit "$missing"
