#!/usr/bin/env bash
# Does the notebook restart without hanging while its Wi-Fi scans? On 2026-12-17 a restart took
# five minutes longer, because the driver still wrote to the chip after it had been put to sleep
# (docs/notes/notebook-updates.md, patches/kernel/virt/virtio/0001).
#
#   tests/notebook/wifi/restart-scan.sh ADDRESS --yes [TIMES] [--keep-log]
#
# RESTARTS THE NOTEBOOK (TIMES times, default 1), so only with the user's word; without --yes it
# says what it would do. It refuses while somebody uses the notebook. Each time: a process that
# init's shutdown does not stop asks for one Wi-Fi scan after the other until the kernel is gone.
# Its requests are seen over adb until init stops adbd, 0.1 s after the command.
# --keep-log, for the VM: the kernel keeps its last messages at this restart, which also prove
# that the scan ran to the very end. They go into the firmware's variable store, which is small:
# on the notebook the kernel had no room for them at the second crash of 2026-12-17.
# Exit code = restarts that hung, showed a PCIe error or proved nothing.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec < /dev/null
addr="${1:?usage: restart-scan.sh ADDRESS --yes [TIMES]}"; [[ "$addr" == *:* ]] || addr="$addr:5555"
if [[ "${2:-}" != --yes ]]; then echo "would restart the notebook ${3:-1} time(s) during a Wi-Fi scan; add --yes"; exit 2; fi
times=1 keep=
for x in "${@:3}"; do if [[ "$x" == --keep-log ]]; then keep=keep-log; else times="$x"; fi; done
[[ "$times" =~ ^[0-9]+$ ]] || { echo "usage: restart-scan.sh ADDRESS --yes [TIMES] [--keep-log]" >&2; exit 2; }
scanlog="$(mktemp)"; trap 'rm -f "$scanlog"' EXIT
a() { timeout 20 adb -s "$addr" "$@" 2>/dev/null; }
die() {   # and no scan loop stays behind
    a shell "su 0 sh -c 'pkill -9 -f scan-until-restar[t]'" > /dev/null
    echo "ERROR: $*" >&2; exit 99
}
connect() { adb disconnect "$addr" > /dev/null 2>&1; timeout 10 adb connect "$addr" > /dev/null 2>&1; [[ "$(a shell getprop sys.boot_completed)" == 1 ]]; }
activity() { a shell dumpsys power | grep -m1 -oE 'lastUserActivityTime=[0-9]+' | cut -d= -f2; }

bad=0
for ((i = 1; i <= times; i++)); do
    connect || die "$addr does not answer"
    if (( i == 1 )); then
        one="$(activity)"; sleep 5; two="$(activity)"
        [[ -n "$one" && -n "$two" ]] || die "cannot see whether the notebook is in use"
        [[ "$one" == "$two" ]] || die "the notebook is in use"
    fi
    [[ -n "$(a shell su 0 iw dev wlan0 info)" ]] || die "no Wi-Fi interface wlan0"
    boot="$(a shell cat /proc/sys/kernel/random/boot_id)"; [[ -n "$boot" ]] || die "no boot id"
    a push "$here/scan-until-restart.sh" /data/local/tmp/scan-until-restart.sh > /dev/null || die "cannot copy the scan script"
    a shell "su 0 sh -c 'cp /data/local/tmp/scan-until-restart.sh /dev/ && rm /data/local/tmp/scan-until-restart.sh'"
    # Not detached on the device: init's shutdown stops every process that is not a child of adbd.
    adb -s "$addr" shell su 0 sh /dev/scan-until-restart.sh $keep > "$scanlog" 2>&1 &
    sleep 3
    a shell su 0 dmesg | grep -q 'scan-test [0-9]* rc=' || die "the scans did not start"
    t0="$(a shell date +%s)"; up0="$(a shell cat /proc/uptime | cut -d' ' -f1)"
    [[ "$t0" =~ ^[0-9]+$ && -n "$up0" ]] || die "no clock"
    a reboot
    for ((s = 0; s < 480; s += 5)); do
        sleep 5
        connect && [[ "$(a shell cat /proc/sys/kernel/random/boot_id)" != "$boot" ]] && break
    done
    connect || die "not back after 8 minutes: look at its screen"
    away="$(a shell "echo \$(( \$(date +%s) - \$(cut -d. -f1 /proc/uptime) - $t0 ))")"
    sleep 20    # the boot log service copies the old kernel's messages early in the boot
    log="$(a shell "su 0 sh -c 'd=\$(ls -dt /mnt/vendor/bootlog/boot-* | head -n 1); cat \$d/pstore/*'" | tr -d '\r' \
        | sed -nE 's/^<[0-9]+>\[ *([0-9.]+)\]\[ *[A-Z0-9]+\] ?(.*)/\1 \2/p' | sort -n | uniq)"
    # How long before init was done the last scan request was accepted (a scan takes seconds).
    gap="$(awk '/scan-test [0-9]+ rc=(0|240)$/ {last = $1} /init: Reboot ending/ {end = $1} END {if (last && end) printf "%.2f", (end > last ? end - last : 0)}' <<<"$log")"
    # The accepted requests (0: a scan starts, 240: one is running) and how long before the restart
    # command the last one came: init stops adbd, and with it this view, 0.1 s after the command.
    read -r seen late < <(tr -d '\r' < "$scanlog" | awk -v t="$up0" '/^scan-test [0-9]+ rc=(0|240) / {n++; last = t - $4} END {printf "%d %.1f\n", n, (last > 0 ? last : 0)}')
    errors="$(grep -cE 'AER:|PCIe Bus Error' <<<"$log")"
    watchdog="$(grep -c 'Reboot monitor still running' <<<"$log")"
    verdict=ok
    if [[ ! "$away" =~ ^[0-9]+$ ]]; then verdict="no time measured"
    elif (( watchdog || away > 120 )); then verdict=HUNG
    elif (( errors )); then verdict="PCIe error"
    elif (( seen < 3 )) || awk -v l="$late" 'BEGIN {exit !(l > 1)}'; then verdict="no scan at the command: proves nothing"
    elif [[ -n "$keep" && -z "$gap" ]] || awk -v g="${gap:-0}" 'BEGIN {exit !(g > 1)}'; then verdict="no scan at the end: proves nothing"; fi
    [[ "$verdict" == ok ]] || bad=$((bad + 1))
    echo "restart $i: $verdict | new kernel ${away:-?} s after the command | scan requests accepted: $seen, the last $late s before the command | old kernel's messages: $([[ -n "$log" ]] && echo "PCIe error lines $errors, init's watchdog $watchdog, last scan ${gap:-?} s before init was done" || echo "not kept")"
    grep -E 'Reboot ending|AER:|Reboot monitor still|rtw88|reboot: ' <<<"$log" | cut -c1-140 | head -n 12 | sed 's/^/    /'
done
echo "bad restarts: $bad of $times"
exit "$bad"
