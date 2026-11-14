#!/usr/bin/env bash
# Collect hardware information about this computer for the Android (AOSP) notebook build.
#
#   bash collect-hw.sh
#
# Run it on the notebook, with an SD card in the card slot so the card reader is listed.
# It asks for the sudo password once (to read the kernel messages).
#
# Writes next to this script (or to ~/mi-hw if this folder is read-only):
#   hw.txt             model, CPU, every device and its driver, card reader, input, sound,
#                      display, Secure Boot state, firmware files the kernel loaded
#   kernel-config.txt  configuration of the running kernel
#
# No serial numbers and no host name are collected; network hardware addresses are masked.
export LC_ALL=C

out="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if touch "$out/.write-test" 2>/dev/null; then
    rm -f "$out/.write-test"
else
    out="$HOME/mi-hw"
    mkdir -p "$out"
fi

echo "Collecting hardware information into $out"
echo "The sudo password is needed to read the kernel messages."
sudo -v || echo "No sudo: the kernel-messages section will be empty."

sec() { printf '\n===== %s =====\n' "$1"; }
{
sec "model"
for k in sys_vendor product_name product_version product_family board_vendor board_name bios_vendor bios_version bios_date; do
    printf '%s: %s\n' "$k" "$(cat /sys/class/dmi/id/$k 2>/dev/null)"
done

sec "kernel"
uname -srm

sec "cpu and memory"
lscpu | grep -E '^(Architecture|Model name|CPU\(s\)|Thread|Core|Flags)'
grep MemTotal /proc/meminfo

sec "pci devices and their drivers"
lspci -nnk

sec "usb devices"
lsusb
lsusb -t

sec "disks and card readers"
lsblk -o NAME,TRAN,TYPE,SIZE,RM,HOTPLUG,MODEL

sec "every device with a driver (bus, device, driver)"
for d in /sys/bus/*/devices/*; do
    [ -e "$d/driver" ] && printf '%s %s %s\n' \
        "$(basename "$(dirname "$(dirname "$d")")")" "${d##*/}" "$(basename "$(readlink "$d/driver")")"
done | grep -v "^cpu " | sort -u

sec "loaded kernel modules"
lsmod | awk 'NR>1 {print $1}' | sort | tr '\n' ' '
echo

sec "input devices"
grep -E '^(I|N|P|H):' /proc/bus/input/devices

sec "sound"
cat /proc/asound/cards
grep -hE '^(Codec|Vendor Id|Subsystem Id):' /proc/asound/card*/codec#* 2>/dev/null

sec "displays"
for c in /sys/class/drm/card*-*; do
    printf '%s %s %s\n' "${c##*/}" "$(cat "$c/status" 2>/dev/null)" "$(head -n1 "$c/modes" 2>/dev/null)"
done

sec "battery, backlight, sensors, sleep"
ls /sys/class/power_supply /sys/class/backlight /sys/bus/iio/devices 2>&1
cat /sys/power/mem_sleep 2>/dev/null

sec "firmware boot mode"
if [ -d /sys/firmware/efi ]; then echo UEFI; else echo "legacy BIOS"; fi
sb=/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c
[ -r "$sb" ] && echo "Secure Boot (1 = on):$(od -An -tu1 -j4 -N1 "$sb")"

sec "kernel messages about firmware files and key drivers"
sudo dmesg | grep -iE 'firmware|microcode|rtsx|\bmmc|sdhci|iwlwifi|ath[0-9]+k|rtw[0-9_]+|mt7[0-9]+|brcmfmac|bluetooth|i915|\bxe\b|snd_hda|sof-audio|i2c_hid|elan|synaptics|touchpad'
} 2>&1 | sed -E 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/xx:xx:xx:xx:xx:xx/g' > "$out/hw.txt"

zcat /proc/config.gz > "$out/kernel-config.txt" 2>/dev/null \
    || cp "/boot/config-$(uname -r)" "$out/kernel-config.txt" 2>/dev/null \
    || echo "Could not find the kernel configuration (no /proc/config.gz, no /boot/config-*)."

echo "Done:"
ls -l "$out/hw.txt" "$out/kernel-config.txt" 2>&1
