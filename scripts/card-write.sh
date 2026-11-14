#!/usr/bin/env bash
# Write the notebook's Android disk image to an SD card and add a "userdata" partition that
# fills the rest of the card. Can also build a card-sized image file for testing in the VM.
# Runs on the host.
#
#   sudo scripts/card-write.sh IMAGE /dev/sdX        write a card; ERASES everything on it
#   scripts/card-write.sh IMAGE /dev/sdX --check     only run the safety checks, write nothing
#   scripts/card-write.sh IMAGE FILE --size 29G      build a card-sized image file instead
#
#   IMAGE        disk image from the build (disk-vda.img of the notebook product)
#   --size SIZE  size of FILE, for example 29G for a 32 GB card (file targets only)
#   --max-gb N   refuse cards larger than N GiB (default 300)
#   --force      overwrite an existing FILE
#
# A card must be a whole removable disk on USB or in a card reader. The script refuses
# internal disks, disks with a filesystem mounted anywhere except under /run/media (where the
# desktop automounts cards), and disks larger than --max-gb. It asks you to type the device
# name before it writes.
set -euo pipefail

die() { echo "ERROR: $*" >&2; exit 1; }
usage() { sed -n '2,18p' "${BASH_SOURCE[0]}"; }

size="" max_gb=300 force=0 check=0 pos=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --size) size="${2:?--size needs a value}"; shift ;;
        --max-gb) max_gb="${2:?--max-gb needs a value}"; shift ;;
        --force) force=1 ;;
        --check) check=1 ;;
        -h|--help) usage; exit 0 ;;
        -*) die "unknown option: $1" ;;
        *) pos+=("$1") ;;
    esac
    shift
done
[[ ${#pos[@]} -eq 2 ]] || { usage >&2; exit 2; }
image="$(realpath -- "${pos[0]}")"
target="${pos[1]}"
for t in sfdisk dd lsblk truncate numfmt; do
    command -v "$t" >/dev/null || die "missing tool: $t"
done

# --- The image ----------------------------------------------------------------
[[ -f "$image" ]] || die "no image at $image"
image_bytes=$(stat -c %s -- "$image")
(( image_bytes > 0 && image_bytes % 512 == 0 )) || die "image size is not a multiple of 512 bytes"
table="$(sfdisk --dump "$image" 2>/dev/null)" || die "cannot read a partition table from $image"
grep -q '^label: gpt' <<<"$table" || die "$image has no GPT partition table"
if grep -q 'name="userdata"' <<<"$table"; then die "$image already has a userdata partition"; fi

# userdata starts at the first 1 MiB boundary after the last partition of the image.
last_end=$(awk -F'[=,]' '/start=/ { e = $2 + $4; if (e > m) m = e } END { print m + 0 }' <<<"$table")
(( last_end > 0 )) || die "no partitions found in $image"
ud_start=$(( (last_end + 2047) / 2048 * 2048 ))
min_bytes=$(( image_bytes + 1024**3 ))

# --- The target ---------------------------------------------------------------
mounted=()
if [[ -b "$target" ]]; then
    kind=card
    dev="$(realpath -- "$target")"
    [[ -z "$size" ]] || die "--size is for file targets only"
    col() { lsblk -dbno "$1" "$dev" | head -n1 | sed 's/^ *//; s/ *$//'; }
    [[ "$(col TYPE)" == disk ]] || die "$dev is not a whole disk (give the disk, not a partition)"
    tran="$(col TRAN)"
    case "$tran" in
        usb|mmc) ;;
        *) die "$dev is connected over '${tran:-unknown}', not USB or a card reader; refusing" ;;
    esac
    [[ "$(col RM)" == 1 || "$(col HOTPLUG)" == 1 ]] || die "$dev is not removable; refusing"
    target_bytes="$(col SIZE)"
    (( target_bytes > 0 )) || die "$dev reports no medium; is a card inserted?"
    (( target_bytes <= max_gb * 1024**3 )) \
        || die "$dev is $(numfmt --to=iec --format=%.1f "$target_bytes"), larger than --max-gb $max_gb; refusing"
    [[ "$(blockdev --getss "$dev" 2>/dev/null || echo 512)" == 512 ]] || die "$dev does not use 512-byte sectors"
    while read -r name mnt; do
        [[ -n "$mnt" ]] || continue
        case "$mnt" in
            /run/media/*) mounted+=("$name") ;;
            *) die "$name is mounted at $mnt, not by the desktop's automounter; unmount it yourself if this really is the card" ;;
        esac
    done < <(lsblk -lnpo NAME,MOUNTPOINT "$dev")
else
    kind=file
    case "$target" in /dev/*) die "$target is not a block device (wrong device name?)" ;; esac
    [[ -n "$size" ]] || die "a file target needs --size (for a 32 GB card use --size 29G)"
    target_bytes=$(numfmt --from=iec "$size") || die "cannot parse --size $size"
    if [[ -e "$target" ]]; then
        [[ -f "$target" ]] || die "$target exists and is not a regular file"
        (( force )) || die "$target exists; use --force to overwrite it"
    fi
fi
(( target_bytes >= min_bytes )) \
    || die "target is $(numfmt --to=iec --format=%.1f "$target_bytes"); need at least $(numfmt --to=iec --format=%.1f "$min_bytes") (image plus 1 GiB for data)"
(( target_bytes % 512 == 0 )) || die "target size is not a multiple of 512 bytes"

echo "image:    $image ($(numfmt --to=iec --format=%.1f "$image_bytes"))"
echo "target:   $target ($kind, $(numfmt --to=iec --format=%.1f "$target_bytes"))"
echo "userdata: starts at sector $ud_start, about $(numfmt --to=iec --format=%.1f $(( target_bytes - ud_start * 512 )))"

if [[ $kind == card ]]; then
    echo
    lsblk -o NAME,TRAN,SIZE,RM,MODEL,FSTYPE,LABEL,MOUNTPOINT "$dev"
    echo
    if (( check )); then echo "Checks passed; nothing was written (--check)."; exit 0; fi
    [[ $EUID -eq 0 ]] || die "writing a card needs root; run: sudo $(realpath -- "${BASH_SOURCE[0]}") $image $dev"
    echo "Everything on $dev will be ERASED."
    read -r -p "Type the device name (${dev##*/}) to continue: " answer </dev/tty
    [[ "$answer" == "${dev##*/}" ]] || die "not confirmed; nothing was written"
    for p in "${mounted[@]}"; do umount "$p"; done
    out="$dev"
    dd if="$image" of="$out" bs=4M oflag=direct conv=fsync status=progress
else
    if (( check )); then echo "Checks passed; nothing was written (--check)."; exit 0; fi
    out="$target"
    rm -f -- "$out"
    truncate -s "$target_bytes" -- "$out"
    dd if="$image" of="$out" bs=4M conv=notrunc,sparse status=none
fi

# --- Grow the partition table to the target and add userdata --------------------
sfdisk --quiet --no-reread --relocate gpt-bak-std "$out"
printf 'start=%s, type=linux, name="userdata"\n' "$ud_start" | sfdisk --quiet --no-reread --append "$out"

got="$(sfdisk --dump "$out" | awk -F'[=,]' '/name="userdata"/ { print $2 + 0 " " $4 + 0 }')"
read -r got_start got_size <<<"$got"
[[ "$got_start" == "$ud_start" ]] || die "userdata was created at sector ${got_start:-?}, expected $ud_start"
(( got_size * 512 >= 512 * 1024**2 )) || die "userdata is smaller than 512 MiB"

# Clear old filesystem signatures so that Android formats userdata on first boot.
dd if=/dev/zero of="$out" bs=1M seek=$(( ud_start / 2048 )) count=16 conv=notrunc,fsync status=none

if [[ $kind == card ]]; then
    sync
    partprobe "$dev" 2>/dev/null || blockdev --rereadpt "$dev" 2>/dev/null || true
    udevadm settle 2>/dev/null || true
fi
sfdisk --verify "$out"
echo
sfdisk --list "$out"
echo
echo "Done: userdata is $(numfmt --to=iec --format=%.1f $(( got_size * 512 )))."
[[ $kind == card ]] && echo "The card can be removed."
exit 0
