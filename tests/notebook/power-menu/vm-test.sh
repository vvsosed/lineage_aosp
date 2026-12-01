#!/bin/bash
# Power button test in a VM that runs the notebook's car image (VM_DIR of that VM).
# QEMU's power button (qmp.py powerdown) is an ACPI button like the notebook's: its press and
# release reach Android together. Changes what is on the VM's screen; ends with the screen on.
#   VM_DIR=~/aosp/vm-pw vm-test.sh OUTDIR
set -u
OUT="${1:?output directory}"; mkdir -p "$OUT"
REPO="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
S=localhost:5555
a() { adb -s "$S" shell "$@"; }
press() { "$REPO/scripts/qmp.py" powerdown >/dev/null; rm -rf "$REPO/scripts/__pycache__"; }
pause() { python3 -I -c "import time; time.sleep($1)"; }
menu() { a 'dumpsys window windows | grep -c "Window{.* LegacyGlobalActions}:"' | tr -d '\r'; }
awake() { a 'dumpsys power' | grep -o -E "mWakefulness=[A-Za-z]+" | head -n 1; }
shot() { adb -s "$S" exec-out screencap -p > "$OUT/$1.png"; }

echo "== policy"; a 'dumpsys window policy | grep -E "mShortPressOnPowerBehavior|mLongPressOnPowerBehavior"'
a 'su 0 sh -c "input keyevent KEYCODE_WAKEUP; logcat -c"'; pause 2

echo "== 1. press with the screen on: the menu"
press; pause 1; echo "after 1 s: menu windows $(menu), $(awake)"; shot 1-menu

echo "== 2. press with the menu open: screen off, menu closed"
press; pause 2; echo "after 2 s: menu windows $(menu), $(awake)"

echo "== 3. press with the screen off: screen on, no menu"
press; pause 2; echo "after 2 s: menu windows $(menu), $(awake)"; shot 3-woken

echo "== 4. press, then a tap outside the menu closes it; the next press opens it again"
press; pause 1; echo "opened: menu windows $(menu)"; a input tap 640 700; pause 1
echo "after the tap outside: menu windows $(menu), $(awake)"
press; pause 1; echo "next press: menu windows $(menu), $(awake)"

echo "== 5. Back closes it; the next press opens it again"
a input keyevent KEYCODE_BACK; pause 1; echo "after Back: menu windows $(menu), $(awake)"
press; pause 1; echo "next press: menu windows $(menu), $(awake)"; shot 5-menu-again
a input keyevent KEYCODE_BACK; pause 1; echo "closed again: menu windows $(menu)"

echo "== log"
a 'logcat -d | grep -E "powerPress|LegacyGlobalActions|GlobalActions|Sleep from power|Going to sleep|Waking up" | grep -v adbd | cut -c1-180'
echo "== crashes: $(a 'logcat -d -b crash | grep -c "FATAL EXCEPTION"' | tr -d '\r')"
