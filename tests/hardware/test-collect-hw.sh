#!/usr/bin/env bash
# docs/hardware/collect-hw.sh against stand-ins: the folder it picks for a model (placeholder
# names, Lenovo's machine-type codes), its refusal to overwrite another machine's inventory,
# what it must keep out (Bluetooth device names, the host name, network addresses, serial numbers
# in battery names), and the kernel-message filter. The DMI folder, the input device list, the
# power supplies, sudo and dmesg are stand-ins; lspci, lsusb and the rest run for real and are not
# checked. Host side, no device:  tests/hardware/test-collect-hw.sh   (exit code = failures)
set -u
repo="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
w="$(mktemp -d)"; trap 'chmod -R u+w "$w"; rm -rf "$w"' EXIT
fails=0
fail() { echo "FAIL $*"; fails=$((fails + 1)); }
mkdir -p "$w/bin" "$w/hw" "$w/home"
cp "$repo/docs/hardware/collect-hw.sh" "$w/hw/"
# sudo as a live system has it: commands run without a password, but "sudo -v" wants one
# (the user's group "sudo" has a rule with a password too), and there is none to give. Its warning
# is the one for a host name that /etc/hosts does not have.
cat > "$w/bin/sudo" <<'SUDO'
#!/bin/sh
echo "sudo: unable to resolve host owner-pc: Name or service not known" >&2
[ "$1" = -v ] && { echo "sudo: a password is required" >&2; exit 1; }
[ "$1" = -n ] && shift
exec "$@"
SUDO
cat > "$w/bin/dmesg" <<'LOG_SCRIPT'
#!/bin/sh
cat <<'LOG'
[    0.10] ACPI: Added _OSI(Module Device)
[    0.20] ACPI: 12 ACPI AML tables successfully acquired and loaded
[    1.00] amdgpu 0000:05:00.0: amdgpu: Fetched VBIOS from VFCT
[    1.10] snd_rn_pci_acp3x 0000:05:00.5: enabling device
[    1.20] iwlwifi 0000:02:00.0: loaded firmware version 77.0
[    1.30] Bluetooth: hci0: RTL: fw version 0x829a7644
[    1.40] systemd[1]: Hostname set to <melanie-laptop>.
[    1.50] rtw_8822bu 1-2:1.0 wlx0013ef112233: renamed from wlan0
[    1.60] r8152 2-1:1.0 enx0013ef445566: loaded firmware rtl8153b-2
[    1.70] rtw_8822bu 1-2:1.0: address 00:13:ef:11:22:33
[    5.00] hid-generic 0005:05AC:0265.0005: input,hidraw4: BLUETOOTH HID v0.01 Keyboard [Owner Name's Keyboard] on 11:22:33:44:55:66
[    5.10] input: Owner Name's Touchpad (AVRCP) as /devices/virtual/input/input30
LOG
LOG_SCRIPT
chmod +x "$w/bin/sudo" "$w/bin/dmesg"
cat > "$w/input-devices" <<'DEV'
I: Bus=0003 Vendor=046d Product=c31c Version=0110
N: Name="Logitech USB Keyboard"
P: Phys=usb-0000:00:14.0-1/input0
H: Handlers=sysrq kbd event3

I: Bus=0005 Vendor=004c Product=0265 Version=0001
N: Name="Owner Name's AirPods (AVRCP)"
P: Phys=11:22:33:44:55:66
H: Handlers=kbd event30

DEV
# The notebook's own supplies, and the battery of a mouse on a cable: the kernel names it after
# the mouse's serial number.
mkdir -p "$w/power/"{ACAD,BAT1,hid-SERIAL12345-battery}
echo Device > "$w/power/hid-SERIAL12345-battery/scope"

machine() {   # $1 = DMI folder, then key=value ...: a stand-in /sys/class/dmi/id
    local d="$1" kv; shift; rm -rf "$d"; mkdir -p "$d"
    for kv in "$@"; do printf '%s\n' "${kv#*=}" > "$d/${kv%%=*}"; done
}
collect() {   # $1 = DMI folder; the script's output goes to $w/out.log
    PATH="$w/bin:$PATH" HOME="$w/home" HW_DMI_DIR="$1" HW_INPUT_DEVICES="$w/input-devices" \
        HW_POWER_SUPPLY="$w/power" bash "$w/hw/collect-hw.sh" > "$w/out.log" 2>&1
}
folder_for() {   # $1 = label, $2 = expected folder, rest = DMI key=value
    local label="$1" want="$2"; shift 2
    machine "$w/dmi" "$@"; rm -rf "$w/hw/$want"
    collect "$w/dmi" || fail "$label: exit $?: $(tail -n 1 "$w/out.log")"
    [[ -s "$w/hw/$want/hw.txt" ]] || fail "$label: no $want/hw.txt (folders: $(cd "$w/hw" && ls -d */ 2>/dev/null | tr '\n' ' '))"
}

# 1. The folder: the product name, unless it is a placeholder or Lenovo's machine type.
folder_for "Xiaomi" tm1709 sys_vendor=TIMI product_name=TM1709 product_version="Mi Laptop 15.6" board_name=TM1709
folder_for "placeholder product name" b550-gaming-x sys_vendor="To be filled by O.E.M." product_name="Default string" board_name="B550 GAMING X"
folder_for "Lenovo" thinkpad-t480 sys_vendor=LENOVO product_name=20L5CTO1WW product_version="ThinkPad T480" board_name=20L5CTO1WW
folder_for "placeholders only" unknown sys_vendor="System manufacturer" product_name="System Product Name" board_name="Default string"

# 2. What the Xiaomi's hw.txt holds: nothing private, no ACPI noise, the drivers.
folder_for "Xiaomi again" tm1709 sys_vendor=TIMI product_name=TM1709 product_version="Mi Laptop 15.6" board_name=TM1709
h="$w/hw/tm1709/hw.txt"
grep -q 'Owner Name' "$h" && fail "a Bluetooth device's name is in hw.txt: $(grep -m1 'Owner Name' "$h" | cut -c1-80)"
grep -q 'Logitech USB Keyboard' "$h" || fail "the USB keyboard is missing from the input devices"
grep -q '11:22:33:44:55:66' "$h" && fail "a Bluetooth address is in hw.txt"
grep -q 'ACPI: Added _OSI' "$h" && fail "ACPI lines pass the kernel-message filter"
grep -q 'owner-pc' "$h" && fail "sudo's warning with the host name is in hw.txt"
grep -q 'melanie-laptop' "$h" && fail "systemd's line with the host name is in hw.txt"
grep -qE '0013ef(112233|445566)' "$h" && fail "an interface named after its address is in hw.txt: $(grep -m1 -oE '[a-z]+0013ef[0-9a-f]+' "$h")"
grep -q '00:13:ef' "$h" && fail "a network address is in hw.txt"
grep -q 'SERIAL12345' "$h" && fail "the serial number in a battery's name is in hw.txt"
for want in ACAD BAT1; do grep -qx "$want" "$h" || fail "power supply $want missing"; done
for want in 'amdgpu 0000:05:00.0' 'snd_rn_pci_acp3x' 'iwlwifi 0000:02:00.0' 'Bluetooth: hci0' 'rtw_8822bu 1-2:1.0 wlx' 'r8152 2-1:1.0 enx'; do
    grep -qF "$want" "$h" || fail "kernel message '$want' missing"
done

grep -q 'password is required\|No sudo' "$w/out.log" && fail "asks for a password where sudo needs none: $(grep -m1 'password is required\|No sudo' "$w/out.log")"

# 3. Another machine that maps to the same folder: nothing is overwritten, the exit code says so.
machine "$w/dmi" sys_vendor="Maker A" product_name="Default string" board_name="Board X"
rm -rf "$w/hw/board-x"; collect "$w/dmi" || fail "machine A: exit $?"
cp "$w/hw/board-x/hw.txt" "$w/a-hw.txt" 2>/dev/null
machine "$w/dmi" sys_vendor="Maker B" product_name="Default string" board_name="Board X"
collect "$w/dmi" && fail "machine B over machine A's folder: exit 0"
cmp -s "$w/a-hw.txt" "$w/hw/board-x/hw.txt" || fail "machine B changed machine A's hw.txt"
grep -qi 'another machine' "$w/out.log" || fail "no message about another machine's inventory: $(tail -n 1 "$w/out.log")"
# The same machine again replaces its own inventory.
machine "$w/dmi" sys_vendor="Maker A" product_name="Default string" board_name="Board X"
echo STALE >> "$w/hw/board-x/hw.txt"
collect "$w/dmi" || fail "machine A again: exit $?"
grep -q STALE "$w/hw/board-x/hw.txt" && fail "machine A again: its old hw.txt was not replaced"

# 4. A folder beside the script that cannot be written: ~/hw-<model>.
machine "$w/dmi" sys_vendor=TIMI product_name=TM1709 board_name=TM1709
rm -rf "$w/hw/tm1709"; chmod a-w "$w/hw"
collect "$w/dmi" || fail "read-only: exit $?"
chmod u+w "$w/hw"
[[ -s "$w/home/hw-tm1709/hw.txt" ]] || fail "read-only: no ~/hw-tm1709/hw.txt"

echo "failures: $fails"
exit "$fails"
