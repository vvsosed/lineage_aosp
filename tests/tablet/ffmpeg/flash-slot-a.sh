#!/usr/bin/env bash
# Write all nine of slot a's build partitions from one build (plan 2026-11-30-tablet-ffmpeg-codecs,
# Task 2) through fastbootd, then restart. Under the standing permission for slot a's build
# partitions: never persist, modemst1/2, fsg, fsc, never slot b, no -w.
#   TAB_SERIAL=... flash-slot-a.sh LOG [OUT]
# Refuses (writes nothing) unless the battery is at 50 % or more in Android and slot a is current.
set -uo pipefail
exec < /dev/null   # adb hands its standard input to the device
S="${TAB_SERIAL:?set TAB_SERIAL}"
LOG="${1:?usage: flash-slot-a.sh LOG [OUT]}"
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
O="${2:-$AOSP_OUT/target/product/J606L}"
PARTS=(boot dtbo vbmeta vbmeta_system recovery system system_ext product vendor)
{
    for p in "${PARTS[@]}"; do [[ -f "$O/$p.img" ]] || { echo "missing $O/$p.img: nothing written"; exit 1; }; done
    [[ "$(adb -s "$S" shell getprop ro.product.device | tr -d '\r')" == J606L ]] || { echo "SERIAL is not a J606L in Android: nothing written"; exit 1; }
    lvl="$(adb -s "$S" shell dumpsys battery | awk '/^  level:/ {print $2}' | tr -d '\r')"
    echo "battery ${lvl:-?} %"
    (( ${lvl:-0} >= 50 )) || { echo "battery below 50 %: nothing written"; exit 1; }
    echo "  adb reboot fastboot"
    adb -s "$S" reboot fastboot
    for i in $(seq 90); do fastboot devices | grep -q "^$S[[:space:]]*fastbootd$" && break; sleep 2; done
    fastboot devices | grep -q "^$S[[:space:]]*fastbootd$" || { echo "no fastbootd after 180 s: nothing written"; exit 1; }
    slot="$(fastboot -s "$S" getvar current-slot 2>&1 | awk '/current-slot:/ {print $2}')"
    echo "fastbootd up, slot ${slot:-?}"
    if [[ "$slot" != a ]]; then echo "current slot is not a: nothing written; still in fastbootd"; exit 1; fi
    for p in "${PARTS[@]}"; do
        echo "  flash ${p}_a $p.img ($(sha256sum "$O/$p.img" | cut -c1-8))"
        fastboot -s "$S" flash "${p}_a" "$O/$p.img" 2>&1 | tail -n 1
    done
    echo "  reboot"
    fastboot -s "$S" reboot 2>&1 | tail -n 1
    date -u +%T
} 2>&1 | sed "s/$S/SERIAL/g" | tee "$LOG"
