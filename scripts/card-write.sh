#!/usr/bin/env bash
# Write the x86_64 PC's Android disk image to an SD card or an SSD and add two partitions
# behind it: "bootlog" (64 MiB, for the boot logs) and "userdata", which fills the rest.
# Can also build a card-sized image file for testing in the VM. Runs on the host.
#
#   sudo scripts/card-write.sh IMAGE /dev/sdX        write a card; ERASES everything on it
#   scripts/card-write.sh IMAGE /dev/sdX --check     only run the safety checks, write nothing
#   scripts/card-write.sh IMAGE FILE --size 29G      build a card-sized image file instead
#
#   IMAGE        disk image from the build (disk-vda.img of the notebook product)
#   --size SIZE  size of FILE, for example 29G for a 32 GB card (file targets only)
#   --max-gb N   refuse disks larger than N GiB (default 300)
#   --internal   the target is a SATA or NVMe disk inside this computer (the SSD sits in an
#                M.2 slot of this PC, or the script runs on the notebook or the NUC itself
#                from a live USB system). Without it only USB disks and card readers are
#                accepted.
#   --force      overwrite an existing FILE
#
# A card or an SSD in a USB adapter must be a whole removable disk on USB or in a card
# reader. The script refuses internal disks unless --internal is given, disks larger than
# --max-gb, and disks with a filesystem mounted anywhere except under /run/media (where the
# desktop automounts cards); with --internal a mount or active swap anywhere on the disk
# stops it, and any other use that the kernel knows of (asked as root). It shows the disk with its model and asks you to type the device name before it
# writes.
set -euo pipefail

die() { echo "ERROR: $*" >&2; exit 1; }
usage() { sed -n '2,25p' "${BASH_SOURCE[0]}"; }

size="" max_gb=300 force=0 check=0 internal=0 pos=() options=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --size) size="${2:?--size needs a value}"; shift ;;
        --max-gb) max_gb="${2:?--max-gb needs a value}"; options+=(--max-gb "$2"); shift ;;
        --force) force=1 ;;
        --check) check=1 ;;
        --internal) internal=1; options+=(--internal) ;;
        -h|--help) usage; exit 0 ;;
        -*) die "unknown option: $1" ;;
        *) pos+=("$1") ;;
    esac
    shift
done
[[ ${#pos[@]} -eq 2 ]] || { usage >&2; exit 2; }
image="$(realpath -- "${pos[0]}")"
target="${pos[1]}"
for t in sfdisk dd lsblk truncate numfmt blockdev; do
    command -v "$t" >/dev/null || die "missing tool: $t"
done

# --- The image ----------------------------------------------------------------
[[ -f "$image" ]] || die "no image at $image"
image_bytes=$(stat -c %s -- "$image")
(( image_bytes > 0 && image_bytes % 512 == 0 )) || die "image size is not a multiple of 512 bytes"
table="$(sfdisk --dump "$image" 2>/dev/null)" || die "cannot read a partition table from $image"
grep -q '^label: gpt' <<<"$table" || die "$image has no GPT partition table"
for name in bootlog userdata; do
    if grep -q "name=\"$name\"" <<<"$table"; then die "$image already has a $name partition"; fi
done

# Two partitions are added behind those of the image, at the first 1 MiB boundary after
# the last one: "bootlog" (64 MiB; the notebook's boot log service makes its file system)
# and "userdata" (the rest).
last_end=$(awk -F'[=,]' '/start=/ { e = $2 + $4; if (e > m) m = e } END { print m + 0 }' <<<"$table")
(( last_end > 0 )) || die "no partitions found in $image"
bl_start=$(( (last_end + 2047) / 2048 * 2048 ))
bl_sectors=$(( 64 * 2048 ))
ud_start=$(( bl_start + bl_sectors ))
min_bytes=$(( image_bytes + 1024**3 ))

# --- The target ---------------------------------------------------------------
mounted=()
# Is an internal disk in use? The kernel does not read the partition table of a disk again while
# a file system or a volume holds it or a partition of it. Root only. Not for USB disks: a
# desktop would mount them again at that moment.
in_use() {
    (( internal && EUID == 0 )) || return 1
    blockdev --rereadpt "$dev" 2>/dev/null || return 0
    # The partitions are gone for a moment; the list of them that the user sees comes next.
    udevadm settle --timeout=10 2>/dev/null || sleep 2
    return 1
}
if [[ -b "$target" ]]; then
    kind=card
    dev="$(realpath -- "$target")"
    [[ -z "$size" ]] || die "--size is for file targets only"
    col() { lsblk -dbno "$1" "$dev" | head -n1 | sed 's/^ *//; s/ *$//'; }
    [[ "$(col TYPE)" == disk ]] || die "$dev is not a whole disk (give the disk, not a partition)"
    tran="$(col TRAN)"
    if (( internal )); then
        [[ "$tran" == sata || "$tran" == nvme ]] \
            || die "--internal is for a SATA or NVMe disk; $dev is connected over '${tran:-unknown}'; refusing"
    else
        case "$tran" in
            usb|mmc) ;;
            sata|nvme) [[ "$tran" == sata ]] && tran=SATA || tran=NVMe
                die "$dev is a $tran disk inside this computer; if it really is the SSD for Android, add --internal" ;;
            *) die "$dev is connected over '${tran:-unknown}', not USB or a card reader; refusing" ;;
        esac
        [[ "$(col RM)" == 1 || "$(col HOTPLUG)" == 1 ]] || die "$dev is not removable; refusing"
    fi
    target_bytes="$(col SIZE)"
    (( target_bytes > 0 )) || die "$dev reports no medium; is a card inserted?"
    (( target_bytes <= max_gb * 1024**3 )) \
        || die "$dev is $(numfmt --to=iec --format=%.1f "$target_bytes"), larger than --max-gb $max_gb; refusing (if it really is the disk for Android, give a higher --max-gb)"
    [[ "$(blockdev --getss "$dev" 2>/dev/null || echo 512)" == 512 ]] || die "$dev does not use 512-byte sectors"
    while read -r name mnt; do
        [[ -n "$mnt" ]] || continue
        (( ! internal )) || die "$name is in use ($mnt); an internal disk must have nothing mounted"
        case "$mnt" in
            /run/media/*) mounted+=("$name") ;;
            *) die "$name is mounted at $mnt, not by the desktop's automounter; unmount it yourself if this really is the card" ;;
        esac
    done < <(lsblk -lnpo NAME,MOUNTPOINT "$dev")
    # In use without a mount point: an LVM, LUKS or RAID volume made of this disk ...
    while read -r name type; do
        [[ "$type" == disk || "$type" == part ]] \
            || die "$name ($type) is made of $dev and is active; refusing (if this really is the disk, switch that volume off first)"
    done < <(lsblk -lnpo NAME,TYPE "$dev")
    # ... or the second disk of a btrfs file system or a ZFS pool, of which lsblk shows nothing.
    in_use && die "$dev is in use (a file system or a pool of several disks?) although nothing of it is mounted; refusing"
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
    if (( check )); then
        echo "Checks passed; nothing was written (--check)."
        (( ! internal || EUID == 0 )) || echo "Not checked: whether something uses the disk without mounting it. Run this with sudo."
        exit 0
    fi
    [[ $EUID -eq 0 ]] || die "writing a card needs root; run: sudo $(realpath -- "${BASH_SOURCE[0]}") $image $dev${options:+ ${options[*]}}"
    echo "Everything on $dev will be ERASED."
    read -r -p "Type the device name (${dev##*/}) to continue: " answer </dev/tty
    [[ "$answer" == "${dev##*/}" ]] || die "not confirmed; nothing was written"
    in_use && die "$dev is in use now; nothing was written"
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

# --- Grow the partition table to the target and add bootlog and userdata --------
sfdisk --quiet --no-reread --relocate gpt-bak-std "$out"
printf 'start=%s, size=%s, type=linux, name="bootlog"\n' "$bl_start" "$bl_sectors" \
    | sfdisk --quiet --no-reread --append "$out"
printf 'start=%s, type=linux, name="userdata"\n' "$ud_start" | sfdisk --quiet --no-reread --append "$out"

# Prints "START SIZE" (in sectors) of the partition with the given name.
created() { sfdisk --dump "$out" | awk -F'[=,]' -v n="name=\"$1\"" 'index($0, n) { print $2 + 0 " " $4 + 0 }'; }
read -r got_start got_size <<<"$(created bootlog)"
[[ "$got_start" == "$bl_start" && "$got_size" == "$bl_sectors" ]] \
    || die "bootlog was created at sector ${got_start:-?} with ${got_size:-?} sectors, expected $bl_start and $bl_sectors"
read -r got_start got_size <<<"$(created userdata)"
[[ "$got_start" == "$ud_start" ]] || die "userdata was created at sector ${got_start:-?}, expected $ud_start"
(( got_size * 512 >= 512 * 1024**2 )) || die "userdata is smaller than 512 MiB"

# Clear old filesystem signatures: Android then formats userdata on first boot, and the
# boot log service makes a new file system in bootlog.
dd if=/dev/zero of="$out" bs=1M seek=$(( bl_start / 2048 )) count=1 conv=notrunc,fsync status=none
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
[[ $kind == card ]] && (( ! internal )) && echo "The card can be removed."
exit 0
