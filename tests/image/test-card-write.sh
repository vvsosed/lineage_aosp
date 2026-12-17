#!/usr/bin/env bash
# scripts/card-write.sh: which disks it takes and which it refuses, and what it makes in a file.
# Nothing is written to a disk. The script needs some real block device as a name, and reads what
# it is from a stand-in lsblk; every such run has --check, and dd, sfdisk and umount are stand-ins
# that only say so if a disk is to be changed.
#   tests/image/test-card-write.sh [PROJECT]   (exit code = failures)
set -u
project="${1:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)}"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
fails=0; fail() { echo "FAIL $*"; fails=$((fails + 1)); }
script="$project/scripts/card-write.sh"
dev="$(find /dev -maxdepth 1 -type b 2>/dev/null | sort | head -n 1)"
[[ -n "$dev" ]] || { echo "no block device in /dev to name"; exit 1; }
real_sfdisk="$(command -v sfdisk)" || { echo "no sfdisk"; exit 1; }

# An image as the build makes it: GPT, the last partition ends inside it
truncate -s 16M "$w/disk.img"
printf 'label: gpt\nstart=2048, size=4096, name="EFI"\nstart=6144, size=8192, name="super"\n' \
    | "$real_sfdisk" --quiet "$w/disk.img"

mkdir "$w/bin"
cat > "$w/bin/lsblk" <<'EOF2'
#!/usr/bin/env bash
case "$*" in
    "-dbno TYPE "*)    echo "${D_TYPE:-disk}" ;;
    "-dbno TRAN "*)    echo "$D_TRAN" ;;
    "-dbno RM "*)      echo "${D_RM:-0}" ;;
    "-dbno HOTPLUG "*) echo "${D_HOTPLUG:-0}" ;;
    "-dbno SIZE "*)    echo "${D_GB:-120}000000000" ;;
    "-lnpo NAME,MOUNTPOINT "*) printf '%b' "${D_MOUNTS:-DISK\nDISKp1\n}" ;;
    "-lnpo NAME,TYPE "*) printf '%b' "DISK disk\nDISKp1 part\n${D_ACTIVE:-}" ;;
    *) [[ -e "$TOUCHED.gone" ]] && echo "(the disk without its partitions)" || echo "(the disk)" ;;
esac
EOF2
cat > "$w/bin/blockdev" <<'EOF2'
#!/usr/bin/env bash
[[ "$1" == --getss ]] && { echo "${D_SECTOR:-512}"; exit 0; }
if [[ "$1" == --rereadpt ]]; then                      # the kernel refuses for a disk in use,
    [[ "${D_BUSY:-0}" == 0 ]] || exit 1
    touch "$TOUCHED.gone"; exit 0                        # else the partitions are gone for a moment
fi
echo "blockdev $*" >> "$TOUCHED"
EOF2
printf '#!/usr/bin/env bash\n[[ "$1" == settle ]] && rm -f "$TOUCHED.gone"\n' > "$w/bin/udevadm"
for t in dd umount partprobe; do printf '#!/usr/bin/env bash\necho "%s $*" >> "$TOUCHED"; exit 1\n' "$t" > "$w/bin/$t"; done
cat > "$w/bin/sfdisk" <<EOF2
#!/usr/bin/env bash
[[ "\$*" == *"$dev"* ]] && { echo "sfdisk \$*" >> "\$TOUCHED"; exit 1; }
exec "$real_sfdisk" "\$@"
EOF2
chmod +x "$w/bin/"*
export TOUCHED="$w/touched"; : > "$TOUCHED"

# disk D_TRAN=... D_GB=... [the script's options]
disk() {
    local e=(); while [[ "${1:-}" == D_* ]]; do e+=("$1"); shift; done
    out="$(env PATH="$w/bin:$PATH" "${e[@]}" "$script" "$w/disk.img" "$dev" "$@" < /dev/null 2>&1)"
}
taken()   { local n="$1"; shift; disk "$@" --check && grep -q 'nothing was written' <<<"$out" || fail "$n: $out"; }
refused() {
    local n="$1" why="$2"; shift 2
    if disk "$@" --check; then fail "$n: taken"; return; fi
    grep -qE "^ERROR: .*($why)" <<<"$out" || fail "$n: not explained ($why): $out"
}
taken   "a card reader"                         D_TRAN=usb D_RM=1
taken   "a disk in a USB adapter"               D_TRAN=usb D_HOTPLUG=1
refused "a USB disk with --internal"            'SATA or NVMe'  D_TRAN=usb D_RM=1 --internal
for kind in sata:SATA nvme:NVMe; do
    t=${kind%:*} T=${kind#*:}
    refused "$T without --internal"             "$T disk inside this computer.*--internal" D_TRAN=$t
    refused "$T without --internal, hot plug"   "$T disk inside this computer.*--internal" D_TRAN=$t D_RM=1 D_HOTPLUG=1
    taken   "$T with --internal"                D_TRAN=$t --internal
    refused "$T, a partition of it"             'not a whole disk'   D_TRAN=$t D_TYPE=part --internal
    refused "$T, mounted"                       'in use \(/home\)'   D_TRAN=$t 'D_MOUNTS=/dev/x\n/dev/x1 /home\n' --internal
    refused "$T, mounted by the desktop"        'in use'             D_TRAN=$t 'D_MOUNTS=/dev/x\n/dev/x1 /run/media/me/A\n' --internal
    refused "$T, swap"                          'in use \(\[SWAP\]'  D_TRAN=$t 'D_MOUNTS=/dev/x\n/dev/x2 [SWAP]\n' --internal
    refused "$T, 1 TB"                          'larger than --max-gb 300'  D_TRAN=$t D_GB=1000 --internal
    taken   "$T, 1 TB, allowed"                 D_TRAN=$t D_GB=1000 --internal --max-gb 1000
    refused "$T, 4096-byte sectors"             '512-byte sectors'   D_TRAN=$t D_SECTOR=4096 --internal
done
# In use without a mount point: lsblk shows an LVM, LUKS or RAID volume on it ...
for use in "/dev/mapper/vg-data lvm" "/dev/mapper/luks-1 crypt" "/dev/md0 raid1"; do
    refused "NVMe with an active volume ($use)" "${use% *}.*${use#* }" D_TRAN=nvme "D_ACTIVE=$use\n" --internal
    refused "USB disk with an active volume ($use)" "${use% *}.*${use#* }" D_TRAN=usb D_RM=1 "D_ACTIVE=$use\n"
done
# ... but not the second disk of a btrfs file system or a ZFS pool: only root can ask the kernel
if (( EUID )); then
    disk D_TRAN=nvme --internal --check; grep -q 'Not checked.*sudo' <<<"$out" || fail "no root: does not say what was not checked: $out"
fi
root=(unshare -r)                                    # root for the script, with no rights on a real disk
(( EUID )) || root=()
if (( ! EUID )) || "${root[@]}" true 2>/dev/null; then
    asroot() { out="$(env PATH="$w/bin:$PATH" "$@" ${root[@]+"${root[@]}"} "$script" "$w/disk.img" "$dev" --internal --check < /dev/null 2>&1)"; }
    asroot D_TRAN=nvme D_BUSY=0 && grep -q 'nothing was written' <<<"$out" && ! grep -q 'Not checked' <<<"$out" || fail "root, a free disk: $out"
    grep -q 'the disk without its partitions' <<<"$out" && fail "root: lists the disk before its partitions are back: $out"
    asroot D_TRAN=nvme D_BUSY=1 && fail "root, a disk in use without a mount point: taken"
    grep -q '^ERROR: .*in use' <<<"$out" || fail "root, a disk in use: not explained: $out"
else echo "skipped: the check for a disk in use (no user namespaces here)"; fi
refused "another kind of disk"                  "connected over 'fc'"  D_TRAN=fc
refused "another kind of disk, --internal"      "connected over 'fc'"  D_TRAN=fc --internal
refused "a disk of an unknown kind"             "connected over 'unknown'"  D_TRAN= --internal

# Without --check and without root: refused, and the command to repeat has the options
if (( EUID )); then
    disk D_TRAN=nvme D_GB=1000 --internal --max-gb 1000 && fail "written without root"
    grep -qE "sudo .*card-write.sh .*$dev --internal --max-gb 1000" <<<"$out" || fail "no root: the command to repeat lacks the options: $out"
fi
[[ ! -s "$TOUCHED" ]] || fail "a disk would have been changed: $(cat "$TOUCHED")"

# A file: the two partitions behind those of the image, userdata to the end
out="$("$script" "$w/disk.img" "$w/new.img" --size 2G < /dev/null 2>&1)" || fail "a file: $out"
t="$("$real_sfdisk" --dump "$w/new.img")"
grep -qE 'start= *14336, size= *131072,.*name="bootlog"' <<<"$t" || fail "bootlog: $t"
grep -qE 'start= *145408, size= *4046848,.*name="userdata"' <<<"$t" || fail "userdata: $t"
"$script" "$w/disk.img" "$w/new.img" --size 2G > /dev/null 2>&1 < /dev/null && fail "an existing file was overwritten without --force"
echo "failures: $fails"
exit "$fails"
