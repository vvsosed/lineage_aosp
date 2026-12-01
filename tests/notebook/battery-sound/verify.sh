#!/bin/bash
# After the battery and Sound screen changes: what does the running system say?
#   verify.sh [ADDRESS]      (192.168.1.84; "localhost" for a VM, which has no battery)
# Reads only, except for one thing: it opens Settings -> Sound when the argument "sound"
# follows the address (that changes what is on the screen: idle machine only).
S="${1:-192.168.1.84}:5555"
adb -s "$S" shell 'su 0 sh -c "
echo == build; getprop ro.build.date; getprop ro.boot.slot_suffix
echo == health service; ps -A -o USER,NAME | grep -i health
echo == power supplies and their labels
for d in /sys/class/power_supply/*; do [ -e \$d ] || continue; echo \"\$(basename \$d): type \$(cat \$d/type 2>/dev/null) scope \$(cat \$d/scope 2>/dev/null) online \$(cat \$d/online 2>/dev/null) capacity \$(cat \$d/capacity 2>/dev/null) status \$(cat \$d/status 2>/dev/null) voltage \$(cat \$d/voltage_now 2>/dev/null) label \$(ls -Z \$d/type | cut -d\\  -f1)\"; done
echo == refusals for the health service in the kernel log; dmesg | grep -c \"avc:  denied.*hal_health_default\"
dmesg | grep \"avc:  denied.*hal_health_default\" | grep -o -E \"name=[^ ]+ dev=[^ ]+ ino=[0-9]+\" | sort | uniq -c | head -n 6
echo == what the health service logged; dmesg | grep -i -E \"healthd|BatteryMonitor\" | tail -n 6 | cut -c1-200
echo == Android battery state; dumpsys battery | grep -E \"AC powered|USB powered|status:|health:|present:|level:|scale:|voltage:|temperature:|technology:\"
echo == top bar property; getprop debug.systembar.battery
echo == car audio; dumpsys car_service --services CarAudioService | grep -E \"Run in legacy mode\"
echo == crashes; logcat -d -b crash | grep -c \"FATAL EXCEPTION\"
"'
if [[ "${2:-}" == sound ]]; then
    adb -s "$S" shell 'logcat -b crash -c; input keyevent KEYCODE_WAKEUP; am start --user 10 -a android.settings.SOUND_SETTINGS >/dev/null 2>&1; sleep 6; echo "== Sound screen: crashes $(logcat -d -b crash | grep -c "FATAL EXCEPTION"), on top: $(dumpsys activity activities | grep -m1 topResumedActivity | grep -o -E "u10 [^ ]+")"'
fi
