#!/usr/bin/env bash
# Install a build of the Lenovo Tab P11 LTE (TB-J606L) on it, slot a, over fastboot: the tablet
# product lineage_J606L or the Android Automotive product lineage_J606L_car. Host side.
#
#   scripts/tab-flash.sh [--yes] IMAGE_DIR
#       IMAGE_DIR: out/target/product/J606L (tablet) or out/target/product/J606L_car (car)
#
# Both products report the device name J606L, so the script names the product it is about to
# write (ro.lineage.device of the image) and, found in Android, the one the tablet runs now.
# The erase (-w) is what makes a change of product safe: a car build cannot use the tablet
# build's user data, nor the other way round.
#
# The same steps as the stock restore of S320435 on 2026-11-28 (lenovo-tab project), with this
# build's images:
#   bootloader: boot_a, dtbo_a, vbmeta_a (--disable-verity --disable-verification),
#               vbmeta_system_a, recovery_a, set_active a, reboot fastboot
#   fastbootd:  system_a, system_ext_a, product_a, vendor_a, -w (erases all user data), reboot
# Nothing else is written, and nothing else can be asked for: the only arguments are --yes and
# the directory. Without --yes the commands are printed and none is run.
#
# The tablet is found one of two ways, and nothing else counts as the tablet:
#   - in Android: the one adb device whose ro.product.device is J606L; its battery level
#     (dumpsys battery) must be at least 50 %; with --yes it is sent to the bootloader;
#   - already in the bootloader: TAB_SERIAL must name it (fastboot cannot read
#     ro.product.device); the battery voltage (getvar battery-voltage) must be at least
#     3800 mV, about half charge for a Li-ion cell at rest.
# Either way exactly one fastboot device must be present, with that serial, `getvar unlocked`
# must say yes, and the real bootloader (not fastbootd) must answer first. The serial is
# never printed.
set -euo pipefail

ADB="${ADB:-adb}"
FASTBOOT="${FASTBOOT:-fastboot}"
MIN_LEVEL=50          # per cent, from Android
MIN_MV=3800           # millivolts, from the bootloader
WAIT_S="${TAB_WAIT_S:-120}"

die() { echo "ERROR: $*" >&2; exit 1; }
usage() { echo "usage: $(basename "$0") [--yes] IMAGE_DIR" >&2; exit 2; }

yes=
dir=
for a in "$@"; do
    case "$a" in
        --yes) yes=1 ;;
        -*) usage ;;
        *) [[ -z "$dir" ]] || die "only one argument besides --yes, the image directory: nothing else can be flashed"
           dir="$a" ;;
    esac
done
[[ -n "$dir" ]] || usage
[[ -d "$dir" ]] || die "no directory $dir"

# --- The images --------------------------------------------------------------
declare -A img=(
    [boot_a]=boot.img [dtbo_a]=dtbo.img [vbmeta_a]=vbmeta.img [vbmeta_system_a]=vbmeta_system.img
    [recovery_a]=recovery.img [system_a]=system.img [system_ext_a]=system_ext.img
    [product_a]=product.img [vendor_a]=vendor.img
)
for p in "${!img[@]}"; do
    [[ -f "$dir/${img[$p]}" ]] || die "no ${img[$p]} in $dir"
done
grep -q -x 'ro.product.vendor.device=J606L' "$dir/vendor/build.prop" 2>/dev/null \
    || die "$dir is not a J606L build (vendor/build.prop has no ro.product.vendor.device=J606L)"
[[ -f "$dir/system/build.prop" ]] || die "no system/build.prop in $dir: it names the product (ro.lineage.device)"
image_product="$(awk -F= '$1 == "ro.lineage.device" { print $2; exit }' "$dir/system/build.prop")"
case "$image_product" in
    J606L|J606L_car) ;;
    *) die "$dir/system/build.prop names no known product (ro.lineage.device: '$image_product')" ;;
esac
echo "image: lineage_$image_product, from $dir"

# --- Finding the tablet ------------------------------------------------------
fb_var() {   # $1 serial, $2 variable -> its value (fastboot prints "name: value" on stderr)
    local out
    out="$("$FASTBOOT" -s "$1" getvar "$2" 2>&1)" || true    # an unknown variable fails
    awk -F': ' -v v="$2" '$1 == v { print $2; exit }' <<<"$out" | tr -d '\r'
}
# A device in the bootloader is listed as "fastboot"; fastboot 37 lists one in fastbootd as
# "fastbootd" (seen on the tablet on 2026-11-29). Both count: is-userspace tells them apart.
fb_serials() { "$FASTBOOT" devices 2>/dev/null | awk '$2 == "fastboot" || $2 == "fastbootd" { print $1 }'; }

serial=
from_android=
mapfile -t adb_serials < <("$ADB" devices 2>/dev/null | awk 'NR > 1 && $2 == "device" { print $1 }')
tabs=()
for s in "${adb_serials[@]}"; do
    [[ "$("$ADB" -s "$s" shell getprop ro.product.device 2>/dev/null | tr -d '\r')" == J606L ]] && tabs+=("$s")
done
if [[ ${#tabs[@]} -gt 1 ]]; then
    die "${#tabs[@]} J606L tablets on adb; connect only one"
elif [[ ${#tabs[@]} -eq 1 ]]; then
    serial="${tabs[0]}"
    from_android=1
    level="$("$ADB" -s "$serial" shell dumpsys battery 2>/dev/null | awk -F': ' '$1 ~ /^ *level$/ { print $2; exit }' | tr -d '\r')" || true
    [[ "$level" =~ ^[0-9]+$ ]] || die "could not read the battery level from Android"
    (( level >= MIN_LEVEL )) || die "battery at $level %; charge it to at least $MIN_LEVEL % first"
    echo "tablet found in Android, battery $level %"
    running="$("$ADB" -s "$serial" shell getprop ro.lineage.device 2>/dev/null | tr -d '\r')" || true
    if [[ "$running" == "$image_product" ]]; then
        echo "the tablet runs lineage_$running, the same product"
    else
        echo "the tablet runs lineage_${running:-<unknown>}; this installs lineage_$image_product in its place"
    fi
else
    [[ -n "${TAB_SERIAL:-}" ]] || die "no J606L on adb; with the tablet already in the bootloader, set TAB_SERIAL"
    serial="$TAB_SERIAL"
fi

run() {      # prints a fastboot or adb command without the serial, runs it with --yes only
    local tool="$1"; shift
    echo "  $(basename "$tool") -s <tablet> $*"
    [[ -n "$yes" ]] || return 0
    # The tool's own output names the device too (fastboot 37: "< waiting for SERIAL >" after
    # a reboot into fastbootd, 2026-11-29): replaced as a fixed string. With pipefail the
    # tool's exit status is the pipeline's.
    "$tool" -s "$serial" "$@" 2>&1 | while IFS= read -r line || [[ -n "$line" ]]; do
        printf '%s\n' "${line//"$serial"/<tablet>}"
    done
}

wait_fastboot() {   # $1 = "no" (bootloader) or "yes" (fastbootd)
    local t=0 n
    while (( t < WAIT_S )); do
        mapfile -t fb < <(fb_serials)
        n=${#fb[@]}
        if (( n == 1 )) && [[ "${fb[0]}" == "$serial" ]]; then
            [[ "$(fb_var "$serial" is-userspace)" == "$1" ]] && return 0
        elif (( n > 1 )); then
            die "$n fastboot devices; connect only the tablet"
        fi
        sleep 2; t=$((t + 2))
    done
    die "the tablet did not appear in $([[ $1 == yes ]] && echo fastbootd || echo the bootloader) within $WAIT_S s"
}

check_bootloader() {
    mapfile -t fb < <(fb_serials)
    (( ${#fb[@]} == 1 )) || die "${#fb[@]} fastboot devices; exactly one, the tablet, must be connected"
    [[ "${fb[0]}" == "$serial" ]] || die "the fastboot device is not the tablet"
    [[ "$(fb_var "$serial" is-userspace)" != yes ]] || die "the tablet is in fastbootd; start from the bootloader"
    [[ "$(fb_var "$serial" unlocked)" == yes ]] || die "the bootloader is not unlocked (getvar unlocked)"
    if [[ -z "$from_android" ]]; then
        local mv
        mv="$(fb_var "$serial" battery-voltage | tr -dc '0-9')"
        [[ -n "$mv" ]] || die "the bootloader reports no battery voltage; start from Android instead"
        (( mv >= MIN_MV )) || die "battery at $mv mV (below $MIN_MV mV, about half charge); charge it first"
        echo "tablet found in the bootloader, battery $mv mV"
    fi
}

# --- The steps ---------------------------------------------------------------
[[ -n "$yes" ]] || echo "Without --yes: the commands are printed, none is run."
if [[ -n "$from_android" ]]; then
    run "$ADB" reboot bootloader
    if [[ -n "$yes" ]]; then wait_fastboot no; fi
fi
if [[ -n "$yes" || -z "$from_android" ]]; then check_bootloader; fi

echo "bootloader:"
run "$FASTBOOT" flash boot_a "$dir/boot.img"
run "$FASTBOOT" flash dtbo_a "$dir/dtbo.img"
run "$FASTBOOT" --disable-verity --disable-verification flash vbmeta_a "$dir/vbmeta.img"
run "$FASTBOOT" flash vbmeta_system_a "$dir/vbmeta_system.img"
run "$FASTBOOT" flash recovery_a "$dir/recovery.img"
run "$FASTBOOT" set_active a
run "$FASTBOOT" reboot fastboot
if [[ -n "$yes" ]]; then wait_fastboot yes; fi

echo "fastbootd:"
run "$FASTBOOT" flash system_a "$dir/system.img"
run "$FASTBOOT" flash system_ext_a "$dir/system_ext.img"
run "$FASTBOOT" flash product_a "$dir/product.img"
run "$FASTBOOT" flash vendor_a "$dir/vendor.img"
run "$FASTBOOT" -w
run "$FASTBOOT" reboot

if [[ -n "$yes" ]]; then
    echo "Done. The first boot formats /data; then: scripts/tab-check.sh"
fi
