#!/usr/bin/env bash
# Task 6: tab-flash.sh against stand-in adb and fastboot that answer queries from the
# environment and log every other command. Nothing here talks to a real device.
set -u
script="${1:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)/scripts/tab-flash.sh}"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
mkdir -p "$w/bin" "$w/img/vendor"
for f in boot dtbo vbmeta vbmeta_system recovery system system_ext product vendor; do : > "$w/img/$f.img"; done
echo 'ro.product.vendor.device=J606L' > "$w/img/vendor/build.prop"
# The product of the image (tab-flash.sh names it since 2026-12-01: the tablet's or the car's).
mkdir -p "$w/img/system"; echo 'ro.lineage.device=J606L' > "$w/img/system/build.prop"

cat > "$w/bin/fastboot" <<'EOF'
#!/usr/bin/env bash
# fastboot 37 lists a device in fastbootd as "fastbootd", in the bootloader as "fastboot".
if [[ "$1" == devices ]]; then
    st=fastboot; grep -q -x 'reboot fastboot' "$FAKE_LOG" 2>/dev/null && st=fastbootd
    [[ -n "${FAKE_START_FASTBOOTD:-}" ]] && st=fastbootd
    for s in $FAKE_FB_DEVICES; do printf '%s\t%s\n' "$s" "$st"; done; exit 0
fi
[[ "$1" == -s ]] && { sn="$2"; shift 2; }
if [[ "$1" == getvar ]]; then
    case "$2" in
        unlocked) v="$FAKE_UNLOCKED" ;;
        battery-voltage) v="${FAKE_MV:-}" ;;
        is-userspace) if [[ -n "${FAKE_START_FASTBOOTD:-}" ]] || grep -q -x 'reboot fastboot' "$FAKE_LOG" 2>/dev/null; then v=yes; else v=no; fi ;;
        *) v= ;;
    esac
    if [[ -z "$v" ]]; then echo "getvar:$2 FAILED (remote: 'GetVar Variable Not found')" >&2; exit 1; fi
    echo "$2: $v" >&2; echo "Finished. Total time: 0.001s" >&2; exit 0
fi
echo "$*" >> "$FAKE_LOG"
# fastboot 37 names the device while it waits for it (seen on 2026-11-29 after reboot fastboot)
[[ -n "${sn:-}" ]] && echo "< waiting for $sn >" >&2
exit 0
EOF
cat > "$w/bin/adb" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == devices ]]; then echo "List of devices attached"; for s in ${FAKE_ADB_DEVICES:-}; do printf '%s\tdevice\n' "$s"; done; exit 0; fi
[[ "$1" == -s ]] && { s="$2"; shift 2; }
case "$*" in
    "shell getprop ro.product.device") [[ "$s" == other* ]] && echo tm1709_car || echo J606L ;;
    "shell getprop ro.lineage.device") echo "${FAKE_RUNNING:-J606L}" ;;
    "shell dumpsys battery") echo "Current Battery Service state:"; echo "  AC powered: false"; echo "  level: $FAKE_LEVEL"; echo "  scale: 100" ;;
    *) echo "adb $*" >> "$FAKE_LOG" ;;
esac
EOF
chmod +x "$w/bin/fastboot" "$w/bin/adb"

fails=0
# $1 name, $2 expected exit ("0" or "fail"), $3 expected log ("" = empty), rest: env and args
check() {
    local name="$1" want="$2" wantlog="$3"; shift 3
    : > "$w/log"
    local out rc
    out="$(env PATH="$w/bin:$PATH" FAKE_LOG="$w/log" TAB_WAIT_S=4 "$@" 2>&1)"; rc=$?
    local log; log="$(cat "$w/log")"
    local ok=1
    if [[ "$want" == fail ]]; then (( rc != 0 )) || ok=0; else (( rc == 0 )) || ok=0; fi
    [[ "$log" == "$wantlog" ]] || ok=0
    if (( ok )); then echo "ok   $name"; else echo "FAIL $name (exit $rc)"; echo "$out" | sed 's/^/     out: /' | tail -4; echo "$log" | sed 's/^/     log: /'; fails=$((fails+1)); fi
    if grep -q -E 'tab[0-9]' <<<"$out"; then echo "FAIL $name: a serial is printed"; fails=$((fails+1)); fi
    if [[ "$want" == fail ]] && ! grep -q 'ERROR\|usage' <<<"$out"; then echo "FAIL $name: refused without a message"; fails=$((fails+1)); fi
}
D="$w/img"
good_android=(FAKE_ADB_DEVICES="other1 tab1" FAKE_FB_DEVICES=tab1 FAKE_UNLOCKED=yes FAKE_LEVEL=80)
good_bl=(TAB_SERIAL=tab1 FAKE_FB_DEVICES=tab1 FAKE_UNLOCKED=yes FAKE_MV=4100)

expected="adb reboot bootloader
flash boot_a $D/boot.img
flash dtbo_a $D/dtbo.img
--disable-verity --disable-verification flash vbmeta_a $D/vbmeta.img
flash vbmeta_system_a $D/vbmeta_system.img
flash recovery_a $D/recovery.img
set_active a
reboot fastboot
flash system_a $D/system.img
flash system_ext_a $D/system_ext.img
flash product_a $D/product.img
flash vendor_a $D/vendor.img
-w
reboot"

# Step 1: refusals; the stand-ins' write log stays empty.
check "partition named on the command line"  fail "" "${good_android[@]}" "$script" --yes modem_a "$D"
check "option outside the allowlist"         fail "" "${good_android[@]}" "$script" --yes --slot=b "$D"
check "battery 30 % (Android)"               fail "" "${good_android[@]/FAKE_LEVEL=80/FAKE_LEVEL=30}" "$script" --yes "$D"
check "battery 3650 mV (bootloader)"         fail "" "${good_bl[@]/FAKE_MV=4100/FAKE_MV=3650}" "$script" --yes "$D"
check "no battery voltage (bootloader)"      fail "" TAB_SERIAL=tab1 FAKE_FB_DEVICES=tab1 FAKE_UNLOCKED=yes "$script" --yes "$D"
check "two fastboot devices"                 fail "" "${good_bl[@]/FAKE_FB_DEVICES=tab1/FAKE_FB_DEVICES=tab1 tab2}" "$script" --yes "$D"
check "fastboot device is not TAB_SERIAL"    fail "" "${good_bl[@]/FAKE_FB_DEVICES=tab1/FAKE_FB_DEVICES=tab9}" "$script" --yes "$D"
check "unlocked: no"                         fail "" "${good_bl[@]/FAKE_UNLOCKED=yes/FAKE_UNLOCKED=no}" "$script" --yes "$D"
check "two J606L on adb"                     fail "" "${good_android[@]/FAKE_ADB_DEVICES=other1 tab1/FAKE_ADB_DEVICES=tab1 tab2}" "$script" --yes "$D"
check "no tablet and no TAB_SERIAL"          fail "" FAKE_ADB_DEVICES=other1 FAKE_FB_DEVICES=tab1 FAKE_UNLOCKED=yes FAKE_MV=4100 "$script" --yes "$D"
check "tablet already in fastbootd"          fail "" FAKE_START_FASTBOOTD=1 "${good_bl[@]}" "$script" --yes "$D"
out="$(env PATH="$w/bin:$PATH" FAKE_LOG="$w/log" TAB_WAIT_S=4 FAKE_START_FASTBOOTD=1 "${good_bl[@]}" "$script" --yes "$D" 2>&1)"
grep -q 'in fastbootd; start from the bootloader' <<<"$out" && echo "ok   tablet in fastbootd: says so" \
    || { echo "FAIL tablet in fastbootd: message was: $(tail -1 <<<"$out")"; fails=$((fails+1)); }
echo 'ro.product.vendor.device=tm1709' > "$D/vendor/build.prop"
check "images of another device"             fail "" "${good_bl[@]}" "$script" --yes "$D"
echo 'ro.product.vendor.device=J606L' > "$D/vendor/build.prop"
echo 'ro.lineage.device=tm1709' > "$D/system/build.prop"
check "an image of no known product"         fail "" "${good_bl[@]}" "$script" --yes "$D"
echo 'ro.lineage.device=J606L_car' > "$D/system/build.prop"
out="$(env PATH="$w/bin:$PATH" FAKE_LOG="$w/log" "${good_bl[@]}" "$script" "$D" 2>&1)"
grep -q '^image: lineage_J606L_car, from ' <<<"$out" && echo "ok   the car product is named" \
    || { echo "FAIL the car product is not named: $(head -1 <<<"$out")"; fails=$((fails+1)); }
echo 'ro.lineage.device=J606L' > "$D/system/build.prop"
rm "$D/recovery.img"
check "an image missing"                     fail "" "${good_bl[@]}" "$script" --yes "$D"
: > "$D/recovery.img"
# From Android, unlocked: no shows up only in the bootloader, after the (logged) reboot.
check "unlocked: no after the reboot"        fail "adb reboot bootloader" "${good_android[@]/FAKE_UNLOCKED=yes/FAKE_UNLOCKED=no}" "$script" --yes "$D"

# Step 2: good answers. Without --yes: printed, nothing run. With --yes: exactly the list.
check "no --yes (Android)"                   0 "" "${good_android[@]}" "$script" "$D"
check "no --yes (bootloader)"                0 "" "${good_bl[@]}" "$script" "$D"
out="$(env PATH="$w/bin:$PATH" FAKE_LOG="$w/log" "${good_android[@]}" "$script" "$D" 2>&1)"
[[ "$(grep -c '^  \(adb\|fastboot\) -s <tablet> ' <<<"$out")" == 14 ]] && echo "ok   14 commands printed" || { echo "FAIL commands printed"; fails=$((fails+1)); }
grep -q '^the tablet runs lineage_J606L, the same product$' <<<"$out" && echo "ok   same product: says so" \
    || { echo "FAIL same product: not said"; fails=$((fails+1)); }
out2="$(env PATH="$w/bin:$PATH" FAKE_LOG="$w/log" FAKE_RUNNING=J606L_car "${good_android[@]}" "$script" "$D" 2>&1)"
grep -q '^the tablet runs lineage_J606L_car; this installs lineage_J606L in its place$' <<<"$out2" && echo "ok   change of product: both named" \
    || { echo "FAIL change of product: not named: $(grep 'tablet runs' <<<"$out2")"; fails=$((fails+1)); }
grep -q 'tab1' <<<"$out" && { echo "FAIL the serial is printed"; fails=$((fails+1)); } || echo "ok   serial not printed"
check "--yes (Android)"                      0 "$expected" "${good_android[@]}" "$script" --yes "$D"
check "--yes (bootloader)"                   0 "$(sed 1d <<<"$expected")" "${good_bl[@]}" "$script" --yes "$D"

echo "failures: $fails"
exit "$fails"
