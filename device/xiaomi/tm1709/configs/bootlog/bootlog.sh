#!/system/bin/sh
#
# Keeps the kernel log and logcat of each boot in /cache/bootlog/boot-N, for the last
# three boots.
#
# /data is encrypted with a key that only this Android installation can use, and a boot
# that fails before adb is reachable leaves nothing else behind. The cache partition is
# plain ext4, so another machine can read it: scripts/card-check.py copies the partition
# to cache.card.img, and
#
#   debugfs -R "rdump /bootlog DIR" cache.card.img
#
# extracts the logs without root. Logging stops two minutes after the boot has completed,
# so a boot costs at most about 10 MiB of the 50 MiB partition, however long Android then
# runs. Started by bootlog.rc.
#
dir=/cache/bootlog
keep=3

i=0
until grep -q ' /cache ' /proc/mounts; do
    i=$((i + 1))
    [ $i -gt 60 ] && exit 1
    sleep 1
done
mkdir -p $dir || exit 1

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

# A restart loses whatever is still in memory, so push the logs to the card every two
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
