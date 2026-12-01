#!/bin/bash
# Plugs a disk file into a running test VM as a USB stick, or pulls it out, through QMP.
#
#     VM_DIR=~/aosp/vm-pw stick.sh plug NAME FILE      NAME: letters and digits, e.g. ext4
#     VM_DIR=~/aosp/vm-pw stick.sh unplug NAME
#
# The stick sits on the VM's USB 3 controller (xhci.0), as vm-run.sh's own --card does.
# Plugged in after the start, a stick does not change the order of disks that GRUB sees.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(git -C "$here" rev-parse --show-toplevel)"
: "${VM_DIR:?set VM_DIR to the directory of the VM}"
export VM_DIR
q() { python3 -I "$repo/scripts/qmp.py" raw "$1"; }
case "${1:-}" in
    plug)
        name="${2:?name}"; file="$(realpath "${3:?file}")"
        q "{\"execute\":\"blockdev-add\",\"arguments\":{\"driver\":\"raw\",\"node-name\":\"stick-$name\",\"file\":{\"driver\":\"file\",\"filename\":\"$file\"}}}"
        q "{\"execute\":\"device_add\",\"arguments\":{\"driver\":\"usb-storage\",\"id\":\"usb-$name\",\"bus\":\"xhci.0\",\"drive\":\"stick-$name\",\"removable\":true}}"
        ;;
    unplug)
        name="${2:?name}"
        q "{\"execute\":\"device_del\",\"arguments\":{\"id\":\"usb-$name\"}}"
        python3 -I -c 'import time; time.sleep(3)'
        q "{\"execute\":\"blockdev-del\",\"arguments\":{\"node-name\":\"stick-$name\"}}"
        ;;
    *) echo "usage: stick.sh plug NAME FILE | unplug NAME" >&2; exit 2 ;;
esac
