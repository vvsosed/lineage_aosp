#!/bin/bash
# After the update to the build with the internal hard disk: what the notebook's first boot
# did. Reads only: nothing is opened on the screen, nothing is written to the hard disk or
# to a stick, no name of a file on the hard disk is printed.
#
#     notebook-verify.sh ADDRESS[:PORT]
set -u
dev="${1:?usage: notebook-verify.sh ADDRESS[:PORT]}"
[[ "$dev" == *:* ]] || dev="$dev:5555"
a() { adb -s "$dev" "$@" < /dev/null; }
r() { a shell "su 0 sh -c '$1'" | tr -d '\r'; }

echo "== the boot"
a shell 'echo "build: $(getprop ro.build.date) | slot: $(getprop ro.boot.slot_suffix) | boot_completed: $(getprop sys.boot_completed) | reason: $(getprop sys.boot.reason)"' | tr -d '\r'
echo "uptime: $(a shell 'cut -d" " -f1 /proc/uptime' | tr -d '\r') s; $(r 'grep -o "BOOT_IMAGE=[^ ]*" /proc/cmdline'); boot log: $(r 'ls /mnt/vendor/bootlog' | tr '\n' ' ')"
r 'snapshotctl dump 2>/dev/null | grep -m1 "Update state"'
echo "fstab: $(a shell 'grep -c "latemount,wait" /vendor/etc/fstab.tm1709' | tr -d '\r') userdata lines with wait"

echo "== the mount of /data in this boot (kernel log)"
k=$(r 'dmesg')
echo "kernel log starts at: $(head -1 <<< "$k" | cut -c1-40)"
echo "lines 'Failed to open /dev/block/dm-N': $(grep -c "Failed to open '/dev/block/dm" <<< "$k"); mounts with a missing device: $(grep -c '(missing),target=/data' <<< "$k")"
grep -E "starting service 'vold'|needsCheckpoint|EXT4-fs \(dm-[0-9]+\): mounted.*r/w|bow: |tm1709-diskguard" <<< "$k" | cut -c1-120 | head -8

echo "== the hard disk"
r 'for d in /sys/block/sd*; do echo "    ${d##*/}: $(readlink -f $d | grep -oE "ata[0-9]+|usb[0-9]+" | head -1) | $(cat $d/device/model) | $(( $(cat $d/size) / 2048 )) MiB | partitions: $(ls -d $d/${d##*/}[0-9]* 2>/dev/null | wc -l)"; done'
a shell 'sm list-disks all; sm list-volumes all' | tr -d '\r' | sed 's/^/    /'
r 'grep -E " /mnt/media_rw/" /proc/mounts' | cut -c1-200 | sed 's/^/    /'
a shell 'logcat -d -b all' | tr -d '\r' | grep -E " vold +: " | grep -E "holds the running system|TYPE=|fsck|Check |mount\.ntfs|Mount |failed|unsupported" | cut -c1-170 | sed 's/^/    /' | tail -14
for m in $(r 'grep -E " /mnt/media_rw/[0-9A-Fa-f-]+ " /proc/mounts' | awk '{print $2}'); do
    echo "    $m: $(r "df -h $m | tail -1" | awk '{print $2" total, "$3" used, "$4" free"}'); entries at the top: $(r "ls -A $m | wc -l")"
done
echo "    driver: $(r 'ps -A -o PID,RSS,ARGS | grep "mount\.ntf[s]"' | cut -c1-90)"

echo "== what Files is offered"
a shell 'content query --user 10 --uri content://com.android.externalstorage.documents/root --projection root_id:title:flags:available_bytes' | tr -d '\r' | sed 's/^/    /'
echo "    root service: $(a shell getprop init.svc.tm1709-rootfiles | tr -d '\r'); $(r 'grep " /mnt/media_rw/android " /proc/mounts' | cut -c1-70)"

echo "== refused by SELinux since boot, by process (all of them)"
grep -E 'avc: +denied' <<< "$k" | grep -oE 'comm="[^"]+"|scontext=u:r:[a-z_0-9]+|tcontext=u:object_r:[a-z_0-9]+' | paste - - - | sort | uniq -c | sort -rn | head -16 | sed 's/^/    /'

echo "== the earlier fixes"
echo "    GPU: $(a shell 'dumpsys SurfaceFlinger | grep -m1 GLES:' | tr -d '\r' | cut -c1-70)"
echo "    Wi-Fi: disable_lps_deep=$(r 'cat /sys/module/rtw88_core/parameters/disable_lps_deep'), driver complaints: $(grep -cE 'failed to leave lps state|failed to send h2c command' <<< "$k")"
echo "    brightness floor: $(r 'getprop vendor.hwc.drm.min_display_brightness'); battery: $(a shell 'dumpsys battery' | tr -d '\r' | grep -E '^ +(level|status|AC powered):' | tr -s ' ' | tr '\n' ';')"
echo "    audio parameters: $(a shell 'service check android.media.audio.IHalAdapterVendorExtension/default' | tr -d '\r'); audioserver pid $(a shell pidof audioserver | tr -d '\r')"
echo "    cameras: $(a shell 'dumpsys media.camera | grep -m1 "Number of camera devices"' | tr -d '\r')"
echo "    Recorder: $(a shell 'sha256sum /product/app/Recorder/Recorder.apk' | cut -c1-8); files in /data/tombstones and /data/anr: $(r "ls /data/tombstones /data/anr 2>/dev/null | grep -cE \"tombstone|anr_\"")"
