#!/usr/bin/env bash
# Collect hardware information about this computer, for an Android build for it.
#
#   bash collect-hw.sh
#
# Run it on the computer itself, under any Linux (a live USB system will do; a recent kernel
# knows more of the hardware), with a card in the card reader if it has one, so the reader
# is listed. It asks for the sudo password once, if sudo needs one (to read the kernel messages).
#
# Writes into a folder named after the model beside this script, or into ~/hw-<model> if that
# cannot be written. The model is the firmware's product name, lowercased (TM1709 -> tm1709);
# where that is a placeholder ("Default string", "To be filled by O.E.M."), the board's name;
# on a Lenovo, the model's name (ThinkPad T480), not the machine type (20L5CTO1WW). A folder
# that holds another machine's inventory is not overwritten: the script stops.
#   hw.txt             model, CPU, every device and its driver, card reader, input, sound,
#                      display, Secure Boot state, firmware files the kernel loaded
#   kernel-config.txt  configuration of the running kernel
#
# No serial numbers and no host name are collected; network hardware addresses are masked, also
# in the names of interfaces (wlx...). Bluetooth devices are left out of the input devices and
# the kernel messages: their names are the ones their owners gave them. Batteries of connected
# devices are left out: the kernel names many of them after the serial number. HW_DMI_DIR,
# HW_INPUT_DEVICES and HW_POWER_SUPPLY are for the test (tests/hardware/test-collect-hw.sh).
export LC_ALL=C
dmi_dir="${HW_DMI_DIR:-/sys/class/dmi/id}"
input_devices="${HW_INPUT_DEVICES:-/proc/bus/input/devices}"
power_supply="${HW_POWER_SUPPLY:-/sys/class/power_supply}"
dmi() { cat "$dmi_dir/$1" 2>/dev/null; }

# A name that the firmware left as a placeholder says nothing about the model.
placeholder() {
    case "$(printf '%s' "$1" | tr 'A-Z' 'a-z' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')" in
        ""|"default string"|"to be filled by o.e.m."|"to be filled by oem"|"system product name"| \
        "system version"|"system manufacturer"|"not applicable"|"not specified"|"none"|"oem"| \
        "o.e.m."|"invalid"|"type1productconfigid"|"0123456789"|"123456789"|"x.x") return 0 ;;
    esac
    return 1
}
name="$(dmi product_name)"
case "$(dmi sys_vendor)" in
    [Ll][Ee][Nn][Oo][Vv][Oo]*) placeholder "$(dmi product_version)" || name="$(dmi product_version)" ;;
esac
placeholder "$name" && name="$(dmi board_name)"
placeholder "$name" && name=""
model="$(printf '%s' "$name" | tr 'A-Z' 'a-z' | tr -cs 'a-z0-9' '-' | sed 's/^-*//; s/-*$//')"
model="${model:-unknown}"
out="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$model"
if mkdir -p "$out" 2>/dev/null && touch "$out/.write-test" 2>/dev/null; then
    rm -f "$out/.write-test"
else
    out="$HOME/hw-$model"
    mkdir -p "$out"
fi

# The lines of hw.txt that say which machine it is.
identity_keys='^(sys_vendor|product_name|product_version|board_vendor|board_name): '
identity() {
    local k
    for k in sys_vendor product_name product_version board_vendor board_name; do printf '%s: %s\n' "$k" "$(dmi "$k")"; done
}
if [[ -f "$out/hw.txt" ]] && ! diff -q <(identity) <(grep -E "$identity_keys" "$out/hw.txt") > /dev/null; then
    echo "$out/hw.txt is the inventory of another machine:" >&2
    grep -E "$identity_keys" "$out/hw.txt" | sed 's/^/    /' >&2
    echo "This machine:" >&2
    identity | sed 's/^/    /' >&2
    echo "Nothing was written. Rename that folder after its machine, then run this again." >&2
    exit 1
fi

echo "Collecting hardware information into $out"
# A live system runs sudo without a password, but "sudo -v" can ask for one there all the same.
if ! sudo -n true 2>/dev/null; then
    echo "The sudo password is needed to read the kernel messages."
    sudo -v || echo "No sudo: the kernel-messages section will be empty."
fi

sec() { printf '\n===== %s =====\n' "$1"; }
{
sec "model"
for k in sys_vendor product_name product_version product_family board_vendor board_name bios_vendor bios_version bios_date; do
    printf '%s: %s\n' "$k" "$(dmi "$k")"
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
# Not the Bluetooth ones (bus 0005), whose names are their owners' (see the top).
awk -v RS= '!/Bus=0005/ {print; print ""}' "$input_devices" | grep -E '^(I|N|P|H):'
bt="$(grep -c 'Bus=0005' "$input_devices" 2>/dev/null)"
echo "(Bluetooth input devices left out: ${bt:-0})"

sec "sound"
cat /proc/asound/cards
grep -hE '^(Codec|Vendor Id|Subsystem Id):' /proc/asound/card*/codec#* 2>/dev/null

sec "displays"
for c in /sys/class/drm/card*-*; do
    printf '%s %s %s\n' "${c##*/}" "$(cat "$c/status" 2>/dev/null)" "$(head -n1 "$c/modes" 2>/dev/null)"
done

sec "battery, backlight, sensors, sleep"
# Not the batteries of connected devices (a mouse, a pen: scope "Device"), see the top.
echo "power supplies:"
left_out=0
for p in "$power_supply"/*; do
    [ -e "$p" ] || continue
    if [ "$(cat "$p/scope" 2>/dev/null)" = Device ]; then left_out=$((left_out + 1)); else echo "${p##*/}"; fi
done
echo "(batteries of connected devices left out: $left_out)"
ls /sys/class/backlight /sys/bus/iio/devices 2>&1
cat /sys/power/mem_sleep 2>/dev/null

sec "firmware boot mode"
if [ -d /sys/firmware/efi ]; then echo UEFI; else echo "legacy BIOS"; fi
sb=/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c
[ -r "$sb" ] && echo "Secure Boot (1 = on):$(od -An -tu1 -j4 -N1 "$sb")"

sec "kernel messages about firmware files and key drivers"
# Lines that name a Bluetooth device (a HID device on bus 0005, BlueZ's AVRCP input) are left out,
# and systemd's, one of which is the host name. sudo's own messages can hold the host name too.
sudo dmesg 2>/dev/null | grep -iE 'firmware|microcode|rtsx|\bmmc|sdhci|iwlwifi|ath[0-9]+k|rtw[0-9_]+|mt7[0-9]+|brcmfmac|bluetooth|i915|\bxe\b|amdgpu|radeon|nouveau|snd_hda|sof-audio|acp[0-9_-]|i2c_hid|elan|synaptics|touchpad' \
    | grep -viE 'BLUETOOTH HID|\(AVRCP\)|\b0005:[0-9a-f]{4}:[0-9a-f]{4}|\bsystemd(-[a-z]+)*\[[0-9]+\]:'
} 2>&1 | sed -E 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/xx:xx:xx:xx:xx:xx/g
    s/\b(en|wl|ww|ib|sl)x[0-9a-f]{12}/\1x<address>/g' > "$out/hw.txt"

zcat /proc/config.gz > "$out/kernel-config.txt" 2>/dev/null \
    || cp "/boot/config-$(uname -r)" "$out/kernel-config.txt" 2>/dev/null \
    || echo "Could not find the kernel configuration (no /proc/config.gz, no /boot/config-*)."

echo "Done:"
ls -l "$out/hw.txt" "$out/kernel-config.txt" 2>&1
