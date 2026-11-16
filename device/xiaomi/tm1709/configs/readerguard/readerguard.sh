#!/system/bin/sh
#
# Keeps Android away from the USB device that the system runs from.
#
# The notebook's USB card reader (14cd:1212) answers a control request correctly, but if
# one arrives while it is transferring data from the card, that data comes back wrong,
# with no error. Measured on 2026-11-15: one process reading 37 files (472 MB) got all of
# them right when nothing else talked to the reader, 5 wrong with one "get string
# descriptor" query every five seconds, and 29 wrong with four a second.
#
# Android sends exactly that query. At every boot, when the system server is ready,
# UsbHostManager lists the USB devices and asks each one for its manufacturer, product and
# serial number strings (libusbhost, usb_device_get_string), the reader included, and that
# is the moment at which Android reads the most files at once. So nearly every boot got a
# wrong read somewhere: a damaged library crashed a service over and over, a damaged
# block inside an unpacked system module restarted the machine, or nothing was noticed.
#
# Android reaches a USB device through its node in /dev/bus/usb. This closes the node of
# the device that the system disk sits on (mode 0000): the system server (user "system",
# without the right to override file permissions) then cannot open it, UsbHostManager
# skips the device ("usb_device_open failed" in logcat), and no app is ever told about
# it. The kernel's own storage driver does not use the node, so the card works as before.
# Any other USB device is left alone, and so is a system disk that is not on USB (the
# virtual machine's ordinary disks).
#
# Started by readerguard.rc before Android's own processes. Check on a running system:
#   dmesg | grep tm1709-readerguard        ls -l /dev/bus/usb/*/
#
for part in super userdata; do
    dev=$(readlink -f /dev/block/by-name/$part 2>/dev/null) || continue
    sys=$(readlink -f /sys/class/block/${dev##*/} 2>/dev/null) || continue
    # .../usb1/1-2/1-2:1.0/host0/target0:0:0/0:0:0:0/block/sda/sda7: go up to the first
    # directory that is a USB device (it has a bus and a device number).
    while [ -n "$sys" ] && [ "$sys" != /sys ]; do
        if [ -f "$sys/busnum" ] && [ -f "$sys/devnum" ]; then
            node=$(printf '/dev/bus/usb/%03d/%03d' "$(cat "$sys/busnum")" "$(cat "$sys/devnum")")
            if [ -c "$node" ] && chmod 0000 "$node"; then
                echo "tm1709-readerguard: closed $node ($(cat "$sys/idVendor"):$(cat "$sys/idProduct"), carries ${dev##*/})" > /dev/kmsg
            else
                echo "tm1709-readerguard: could NOT close $node (carries ${dev##*/})" > /dev/kmsg
            fi
            break
        fi
        sys=${sys%/*}
    done
done
