#!/bin/bash
# What Android makes of the internal hard disk, of USB disks, and of its own directories
# as the storage "Android system". Reads only: it mounts nothing, starts no app and writes
# nothing; for the notebook and for a VM.
#
#     storagecheck.sh ADDRESS[:PORT]          (VM: localhost)
set -u
dev="${1:?usage: storagecheck.sh ADDRESS[:PORT]}"
[[ "$dev" == *:* ]] || dev="$dev:5555"
a() { adb -s "$dev" "$@" < /dev/null; }

echo "build:                 $(a shell getprop ro.build.date)"
echo "fstab lines for vold:"
a shell 'grep -v "^#" /vendor/etc/fstab.$(getprop ro.boot.fstab_suffix) | grep voldmanaged' | tr -d '\r' | sed 's/^/    /'
echo "NTFS programs (vold wants all three):"
a shell "su 0 ls -lZ /system/bin/fsck.ntfs /system/bin/mkfs.ntfs /system/bin/mount.ntfs 2>&1" | awk '{print "    " $1, $5, $NF}'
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
echo "disks Android manages (sm list-disks all):"
a shell 'sm list-disks all' | sed 's/^/    /'
echo "volumes (sm list-volumes all):"
a shell 'sm list-volumes all' | sed 's/^/    /'
echo "mounted below /mnt/media_rw:"
a shell 'grep -E " /mnt/media_rw/" /proc/mounts' | awk '{print "    " $1, $2, $3, $4}' | cut -c1-200
echo "NTFS driver processes:"
a shell 'ps -A -o PID,USER,LABEL,ARGS | grep -E "mount[.]ntfs"' | cut -c1-200 | sed 's/^/    /'
echo "the service for Android's own directories:"
echo "    state: $(a shell getprop init.svc.tm1709-rootfiles | tr -d '\r'), property: $(a shell getprop debug.externalstorage.system_view | tr -d '\r')"
a shell 'su 0 dmesg' | grep 'tm1709-rootfiles:' | tail -6 | sed -E 's/^.*tm1709-rootfiles:/    tm1709-rootfiles:/' | cut -c1-200
echo "what the Files app is offered (roots of the storage provider, user 10):"
a shell 'content query --user 10 --uri content://com.android.externalstorage.documents/root --projection root_id:title:flags:document_id 2>&1' | sed 's/^/    /' | cut -c1-200
echo "vold's lines about disks since boot:"
a shell 'logcat -d -b all -s vold:*' 2>/dev/null | grep -E 'holds the running system|Disk at|unsupported filesystem|failed|Failed|Check OK|Mount OK|fsType|ntfs' | tail -14 | cut -c1-200 | sed 's/^/    /'
echo "refused by SELinux since boot (vold, the file system checks and drivers, storage; none expected):"
den=$(mktemp)
a shell 'su 0 dmesg' | grep -E 'avc: +denied' | grep -E 'vold|fsck|ntfs|fuse|sdcard|mnt_media_rw|externalstorage|mediaprovider|sd_device|vold_device|rootfiles' > "$den"
# Three refusals come with every stick and change nothing (usbcheck.sh of
# ~/aosp/logs/usb-storage-2026-11-19 explains each).
# A fourth is older than all of this (in the notebook's first boot log of 2026-11-14): vold
# opening the top directory of the persist partition, in the boots where it trims.
known='comm="e2fsck" name="bootstrap"|comm="fsck.exfat".*dev="sysfs"|\{ quotaget \}.*scontext=u:r:installd:s0 tcontext=u:object_r:sdcard_posix:s0|\{ read \}.*scontext=u:r:vold:s0 tcontext=u:object_r:persist_file:s0 tclass=dir'
grep -vE "$known" "$den" | sed -E 's/^.*avc: +denied/    denied/' | cut -c1-230 | awk '!seen[$0]++' | head -14
echo "    (not counted: $(grep -cE "$known" "$den") known and harmless refusals: three kinds that come with every stick, and vold at the persist partition)"
rm -f "$den"
