#!/bin/bash
# What Android makes of the USB disks that are plugged in. Reads only: it mounts nothing,
# starts no app and writes nothing; for the notebook and for a VM.
#
#     usbcheck.sh ADDRESS[:PORT]          (VM: localhost)
set -u
dev="${1:?usage: usbcheck.sh ADDRESS[:PORT]}"
[[ "$dev" == *:* ]] || dev="$dev:5555"
a() { adb -s "$dev" "$@" < /dev/null; }

echo "build:                 $(a shell getprop ro.build.date)"
echo "fstab line for USB:    $(a shell 'grep -v "^#" /vendor/etc/fstab.$(getprop ro.boot.fstab_suffix) | grep -c voldmanaged=usb' | tr -d '\r')  (0 = Android mounts no USB disk)"
echo "disks the kernel has (sd*, mmcblk*), with the bus each is on:"
adb -s "$dev" shell su 0 sh -s <<'EOS' | sed 's/^/    /'
for d in /sys/block/sd* /sys/block/mmcblk*; do
    [ -e "$d" ] || continue
    p=$(readlink -f "$d")
    case "$p" in */usb*) bus=USB ;; */ata*) bus=SATA ;; *) bus=other ;; esac
    echo "$(basename "$d"): $bus, $(( $(cat "$d/size") / 2048 )) MiB, $(cat "$d/device/model" 2>/dev/null)"
done
echo "the system's own disk holds /metadata: $(grep -E ' /metadata ' /proc/mounts | cut -d' ' -f1)"
EOS
echo "disks Android manages as removable (sm list-disks all):"
a shell 'sm list-disks all' | sed 's/^/    /'
echo "volumes (sm list-volumes all):"
a shell 'sm list-volumes all' | sed 's/^/    /'
echo "mounted for the user's files (/mnt/media_rw):"
a shell 'grep -E " /mnt/media_rw/" /proc/mounts' | awk '{print "    " $1, $2, $3, $4}' | cut -c1-230
echo "what the Files app is offered (roots of the storage provider, user 10):"
a shell 'content query --user 10 --uri content://com.android.externalstorage.documents/root --projection root_id:title:summary:available_bytes 2>&1' | sed 's/^/    /' | cut -c1-200
echo "vold's lines about disks since boot:"
a shell 'logcat -d -b all -s vold:*' 2>/dev/null | grep -E 'holds the running system|Disk at|unsupported filesystem|failed|Failed|public:|Found disk|fsType' | tail -12 | cut -c1-200 | sed 's/^/    /'
echo "refused by SELinux since boot (vold, the file system checks, storage; none expected):"
den=$(mktemp)
a shell 'su 0 dmesg' | grep -E 'avc: +denied' | grep -E 'vold|fsck|sdcard|mnt_media_rw|externalstorage|mediaprovider|sd_device|vold_device' > "$den"
# Three refusals come with every stick and change nothing: e2fsck is built to run
# before the system's libraries are there and looks into /system/lib64/bootstrap first
# (ext4 sticks); fsck.exfat tries to list the stick's directory in /sys; and installd
# asks every mounted block device whether it keeps disk quotas, which it may not ask an
# ext4 stick (label sdcard_posix; LineageOS's own policy has the same gap): the answer
# "no quotas here" is the right one for a stick. The checks run all the same (vold logs
# their result).
known='comm="e2fsck" name="bootstrap"|comm="fsck.exfat".*dev="sysfs"|\{ quotaget \}.*scontext=u:r:installd:s0 tcontext=u:object_r:sdcard_posix:s0'
grep -vE "$known" "$den" | sed -E 's/^.*avc: +denied/    denied/' | cut -c1-220 | awk '!seen[$0]++' | head -12
echo "    (not counted: $(grep -cE "$known" "$den") refusals that come with every stick, known and harmless)"
rm -f "$den"
