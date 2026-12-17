#!/usr/bin/env bash
# Host side: write the build's logical partitions (and vbmeta_system) to slot a through fastbootd,
# then restart. The serial is masked in the log.  TAB_SERIAL=... flash-logical.sh LOG PART...
set -euo pipefail
exec </dev/null
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
S="${TAB_SERIAL:?}"; O="$AOSP_OUT/target/product/J606L"; log="$1"; shift
allowed=" vbmeta_system system system_ext product vendor "
for p in "$@"; do [[ "$allowed" == *" $p "* ]] || { echo "refused: $p"; exit 1; }; done
{
    lvl="$(adb -s "$S" shell dumpsys battery | awk -F': ' '/^  level/ { print $2 }' | tr -d '\r')"
    echo "battery $lvl %"; (( lvl >= 50 )) || { echo "battery below 50 %"; exit 1; }
    echo "  adb reboot fastboot"; adb -s "$S" reboot fastboot
    for i in $(seq 90); do fastboot devices | grep -q "^$S[[:space:]]*fastbootd" && break; sleep 2; done
    slot="$(fastboot -s "$S" getvar current-slot 2>&1 | awk '/current-slot:/ { print $2 }')"
    echo "fastbootd up, slot $slot"; [[ "$slot" == a ]] || { echo "not slot a: nothing written"; exit 1; }
    for p in "$@"; do
        echo "  flash ${p}_a $p.img ($(sha256sum "$O/$p.img" | cut -c1-8))"
        fastboot -s "$S" flash "${p}_a" "$O/$p.img" 2>&1 | tail -1
    done
    echo "  reboot"; fastboot -s "$S" reboot 2>&1 | tail -1
    date -u +%T
} 2>&1 | sed "s/$S/SERIAL/g" | tee "$log"
