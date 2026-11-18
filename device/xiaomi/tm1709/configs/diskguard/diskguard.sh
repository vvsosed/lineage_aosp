#!/system/bin/sh
#
# Keeps Android away from the notebook's other internal disk.
#
# Since 2026-11-16 the kernel has the SATA driver, so that Android can be started from a
# SATA SSD in the internal M.2 slot. The 2.5" hard disk with the owner's data hangs on
# the same controller and is therefore visible too. Nothing in this build mounts it (the
# fstab has no line for it and none that hands disks to vold), but a visible disk can be
# written by anything that runs as root, a mistyped command included.
#
# This detaches every SATA disk that Android does not run from: writing 1 to
# /sys/block/sdX/device/delete removes the disk from the kernel (libata then logs
# "detaching"), and its device nodes and by-name links go with it. It is back at the
# next boot, or after a rescan of the controller, which nothing here asks for. Whether
# it returns after suspend and resume has not been tried.
#
# Android started from a USB disk or card owns no SATA disk: then all of them go, an
# Android SSD in the M.2 slot included. USB disks are never touched.
#
# Check: dmesg | grep tm1709-diskguard ; ls /sys/block

own=
for part in super userdata; do
    dev=$(readlink -f /dev/block/by-name/$part 2>/dev/null) || continue
    # /sys/class/block/sda2 -> .../ata3/host2/target2:0:0/2:0:0:0/block/sda/sda2
    sys=$(readlink -f /sys/class/block/${dev##*/} 2>/dev/null) || continue
    sys=${sys%/*}
    own="$own ${sys##*/}"
done
if [ -z "$own" ]; then
    echo "tm1709-diskguard: system disk not found, nothing detached" > /dev/kmsg
    exit 0
fi

for disk in /sys/block/sd*; do
    [ -e "$disk/device/delete" ] || continue
    name=${disk##*/}
    case "$(readlink -f "$disk")" in
        */ata[0-9]*/host*) ;;
        *) continue ;;
    esac
    case " $own " in
        *" $name "*) continue ;;
    esac
    what="$(cat "$disk/device/model" 2>/dev/null | tr -s ' '), $(( $(cat "$disk/size") / 2048 )) MiB"
    if echo 1 > "$disk/device/delete" 2>/dev/null; then
        echo "tm1709-diskguard: detached $name ($what)" > /dev/kmsg
    else
        echo "tm1709-diskguard: could NOT detach $name ($what)" > /dev/kmsg
    fi
done
