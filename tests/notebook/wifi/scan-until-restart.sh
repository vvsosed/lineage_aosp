#!/system/bin/sh
# Runs on the notebook, as root, started by restart-scan.sh from a copy in /dev (a file open on
# /data would keep init from unmounting it). Asks for one Wi-Fi scan after the other until the
# kernel is gone, and writes each request, with the uptime, into the kernel log and to its output.
#   scan-until-restart.sh [keep-log]     keep-log: the kernel keeps its last messages at a normal
#                                        restart too (see restart-scan.sh)
cd /
# init's shutdown leaves the children of adbd alone until it stops adbd, with everything in
# adbd's control group: so be a child of adbd, but outside that group.
trap '' HUP TERM PIPE
echo $$ > /sys/fs/cgroup/cgroup.procs
[ "$1" = keep-log ] && echo Y > /sys/module/printk/parameters/always_kmsg_dump
# init unmounts the APEX modules, the program loader among them, before it ends: use the copies
# of the loader and of libc that the early boot uses.
export LD_LIBRARY_PATH=/system/lib64/bootstrap:/system/lib64
iw="/system/bin/bootstrap/linker64 $(command -v iw)"
n=0
while true; do
    $iw dev wlan0 scan trigger > /dev/null 2>&1      # 0: a scan starts; 240: one is running
    line="scan-test $n rc=$?"
    echo "$line" > /dev/kmsg
    read up rest < /proc/uptime && echo "$line $up"
    n=$((n + 1))
    /system/bin/bootstrap/linker64 /system/bin/toybox sleep 0.2 || break
done
