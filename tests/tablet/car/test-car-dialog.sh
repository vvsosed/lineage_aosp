#!/usr/bin/env bash
# The tablet running lineage_J606L_car (reads only): does the car's alert dialog take this
# product's layout, with the custom panel below the message (the "Always allow from this
# computer" checkbox of the USB debugging dialog was drawn over the key's fingerprint)?
#   test-car-dialog.sh     one ok/FAIL line per check; exit code = failures, 100 when no car
#                          product on adb (both tablet products report J606L)
# Serial: TAB_SERIAL or the one J606L on adb. The dialog itself cannot be opened from the shell
# (SystemUI does not export it): the checks ask the overlay manager and the resource lookup of
# the Driver (user 10), and print only the overlay's state and the package that the layout comes
# from (the lookup's configuration line holds the SIM's network code).
set -uo pipefail
exec < /dev/null   # adb hands its standard input to the device
PKG=android.overlay.j606l_car
AOSP=android.car.visual.rro
S="${TAB_SERIAL:-}"
if [[ -z "$S" ]]; then
    for s in $(adb devices | awk 'NR > 1 && $2 == "device" { print $1 }'); do
        [[ "$(adb -s "$s" shell getprop ro.product.device </dev/null | tr -d '\r')" == J606L ]] && S="$s"
    done
fi
[[ -n "$S" ]] || { echo "no J606L on adb"; exit 100; }
sh() { adb -s "$S" shell "$@" 2>&1 | tr -d '\r'; }
fail=0
ok()  { echo "ok    $*"; }
bad() { echo "FAIL  $*" | sed "s/$S/SERIAL/g"; fail=$((fail + 1)); }

[[ "$(sh getprop sys.boot_completed)" == 1 ]] || { echo "boot not completed (recovery?)"; exit 100; }
# Both tablet products report J606L: the car one says automotive.
c="$(sh getprop ro.build.characteristics)"
[[ "$c" == automotive ]] || { echo "not the car product (ro.build.characteristics=${c:-?})"; exit 100; }
list="$(sh cmd overlay list --user 10 android)"
[[ -n "$list" ]] || { echo "no answer from the overlay manager"; exit 100; }
mine="$(grep -n -F " $PKG" <<<"$list" | head -1)"
aosp="$(grep -n -F " $AOSP" <<<"$list" | head -1)"
[[ "$mine" == *"[x] $PKG" ]] && ok "$PKG enabled for user 10" || bad "$PKG for user 10: '${mine#*:}'"
if [[ -n "$mine" && -n "$aosp" ]] && (( ${mine%%:*} > ${aosp%%:*} )); then
    ok "$PKG after $AOSP (wins over it)"
else bad "$PKG not after $AOSP in the overlay order"; fi
best="$(sh cmd overlay lookup --user 10 --verbose android android:layout/car_alert_dialog | grep -m1 '^Best matching')"
[[ "$best" == *" of $PKG" ]] && ok "car_alert_dialog: $best" || bad "car_alert_dialog: '${best:-no answer}'"
exit "$fail"
