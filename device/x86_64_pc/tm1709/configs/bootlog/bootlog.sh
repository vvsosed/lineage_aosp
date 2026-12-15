#!/system/bin/sh
#
# Keeps the kernel log and logcat of each boot in /mnt/vendor/bootlog/boot-N, for the
# last three boots.
#
# /data is encrypted with a key that only this Android installation can use, and a boot
# that fails before adb is reachable leaves nothing else behind. The logs are therefore
# kept on a small partition of their own, "bootlog" (64 MiB): scripts/card-write.sh adds
# it behind the partitions of the image, and this script makes a plain ext4 file system
# in it when it finds none. (The two-slot disk layout has no cache partition, where the
# logs were kept before.) Another machine can read the partition: scripts/card-check.py
# copies it to bootlog.card.img, and
#
#   debugfs -R "rdump / DIR" bootlog.card.img
#
# extracts the logs without root. Logging stops two minutes after the boot has completed,
# so a boot costs at most about 10 MiB, however long Android then runs. Started by
# bootlog.rc.
#
dev=/dev/block/by-name/bootlog
dir=/mnt/vendor/bootlog
keep=3

# A disk written without the partition (an image from before it existed): no log.
i=0
until [ -b $dev ]; do
    i=$((i + 1))
    [ $i -gt 30 ] && exit 1
    sleep 1
done

# ext4 keeps the number 0xEF53 at byte 1080. Only a partition without it is formatted:
# one that has a file system and cannot be mounted may hold the logs that are wanted.
has_ext4() {
    [ "$(dd if=$dev bs=1 skip=1080 count=2 2>/dev/null | od -An -tx1 | tr -d ' \n')" = 53ef ]
}
mount_log() {
    mount -t ext4 -o nodev,nosuid,noexec,noatime $dev $dir 2>/dev/null
}
mkdir -p $dir || exit 1
if ! grep -q " $dir " /proc/mounts; then
    has_ext4 || mke2fs -q -F -t ext4 -L bootlog $dev || exit 1
    if ! mount_log; then
        e2fsck -fy $dev > /dev/null 2>&1
        mount_log || exit 1
    fi
fi

n=$(cat $dir/count 2>/dev/null)
n=$(( ${n:-0} + 1 ))
echo $n > $dir/count
for old in $dir/boot-*; do
    [ -d "$old" ] || continue
    [ "${old##*-}" -le $((n - keep)) ] && rm -rf "$old"
done

b=$dir/boot-$n
mkdir -p $b
{
    date -u '+started %Y-%m-%d %H:%M:%S UTC'
    echo "slot $(getprop ro.boot.slot_suffix | tr -d _)"
    cat /proc/cmdline
} > $b/info.txt
fsync $b/info.txt $dir/count 2>/dev/null

# The end of an earlier boot that died in a kernel panic. A panic never reaches the files
# below (they are written by processes, and a panic stops those first), but this kernel
# saves its last messages in the firmware's variable store (efi_pstore), where they show
# up in /sys/fs/pstore at the next boot. Copied here and then removed: the store is small,
# and what is left in it would be copied again at every boot.
for f in /sys/fs/pstore/*; do
    [ -f "$f" ] || continue
    mkdir -p $b/pstore
    cat "$f" > "$b/pstore/${f##*/}" && rm -f "$f"
done
[ -d $b/pstore ] && fsync $b/pstore/* 2>/dev/null

# dmesg flushes every line (toybox marks it line-buffered); logcat writes each entry
# as it arrives and keeps two files of 4 MiB.
dmesg -w > $b/kernel.txt &
kernel_pid=$!
logcat -b all -v threadtime -f $b/logcat.txt -r 4096 -n 1 &
logcat_pid=$!

# A restart loses whatever is still in memory, so push the logs to the disk every two
# seconds (fsync of these files only; "sync" would wait for everything Android writes).
t=0
completed_at=
while true; do
    sleep 2
    t=$((t + 2))
    fsync $b/kernel.txt $b/logcat.txt 2>/dev/null
    if [ -z "$completed_at" ]; then
        [ "$(getprop sys.boot_completed)" = 1 ] && completed_at=$t
    elif [ $((t - completed_at)) -ge 120 ]; then
        break
    fi
done

kill $kernel_pid $logcat_pid 2>/dev/null
echo "boot completed after ${completed_at} s of logging; logging stopped at ${t} s" >> $b/info.txt
fsync $b/kernel.txt $b/logcat.txt $b/info.txt 2>/dev/null
