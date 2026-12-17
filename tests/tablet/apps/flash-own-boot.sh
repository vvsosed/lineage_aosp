#!/usr/bin/env bash
# Write the build's own boot.img to boot_a from the bootloader and restart. TAB_SERIAL=... flash-own-boot.sh LOG
set -uo pipefail
exec < /dev/null
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
S="${TAB_SERIAL:?}"; O="$AOSP_OUT/target/product/J606L"
{
    echo "boot.img $(sha256sum "$O/boot.img" | cut -c1-8)"
    if ! fastboot devices | grep -q "^$S[[:space:]]*fastboot$"; then
        adb -s "$S" reboot bootloader
        for i in $(seq 60); do fastboot devices | grep -q "^$S[[:space:]]*fastboot$" && break; sleep 2; done
    fi
    mv=$(fastboot -s "$S" getvar battery-voltage 2>&1 | awk '/battery-voltage:/ {print $2}')
    slot=$(fastboot -s "$S" getvar current-slot 2>&1 | awk '/current-slot:/ {print $2}')
    echo "battery ${mv:-?} mV, slot ${slot:-?}"
    if [[ "$slot" == a && "${mv:-0}" -ge 3800 ]]; then
        fastboot -s "$S" flash boot_a "$O/boot.img" 2>&1 | tail -2
        fastboot -s "$S" reboot 2>&1 | tail -1
    else
        echo "nothing written"
    fi
    date -u +%T
} 2>&1 | sed "s/$S/SERIAL/g" | tee "$1"
