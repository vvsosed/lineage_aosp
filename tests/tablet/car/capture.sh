#!/usr/bin/env bash
# Records every boot attempt of the tablet over adb: logcat of all buffers while it runs, then
# a few properties. One directory per attempt. Ends after 25 minutes.
#   TAB_SERIAL=... capture.sh OUTDIR      (the serial is masked in what it writes)
exec < /dev/null
S="${TAB_SERIAL:?set TAB_SERIAL}"; L="${1:?usage: TAB_SERIAL=... capture.sh OUTDIR}"; mkdir -p "$L"; end=$((SECONDS + 1500)); n=0
mask() { sed -e "s/$S/SERIAL/g"; }
while (( SECONDS < end )); do
    if adb -s "$S" get-state 2>/dev/null | grep -q device; then
        n=$((n + 1)); d="$L/attempt-$n"; mkdir -p "$d"
        echo "$(date -u +%H:%M:%S) attempt $n: adb up" | tee -a "$L/attempts.txt"
        adb -s "$S" shell 'getprop ro.boot.bootreason; getprop sys.boot.reason.last; getprop ro.boot.slot_suffix; getprop ro.build.date; getprop ro.debuggable; getprop sys.boot_completed; cat /proc/uptime' 2>&1 | mask > "$d/props-start.txt"
        adb -s "$S" logcat -b all -v threadtime 2>&1 | mask > "$d/logcat.txt"
        echo "$(date -u +%H:%M:%S) attempt $n: logcat ended ($(wc -l < "$d/logcat.txt") lines)" | tee -a "$L/attempts.txt"
        while adb -s "$S" get-state 2>/dev/null | grep -q device; do
            adb -s "$S" shell 'getprop sys.boot_completed; getprop sys.boot.reason' 2>&1 | mask >> "$d/props-later.txt"; sleep 5
        done
    fi
    sleep 1
done
