#!/usr/bin/env bash
# The first checks of a lineage_J606L build on the Lenovo Tab P11 LTE, over adb (USB).
# Host side, reads only: it starts, stops and writes nothing on the tablet.
#
#   scripts/tab-check.sh            the one adb device whose ro.product.device is J606L
#   TAB_SERIAL=... scripts/tab-check.sh
#
# One line per check, "ok" or "PROBLEM"; the exit code is the number of problems. Two checks
# need the user as well: Wi-Fi is connected only after they picked a network, and whether a
# sound is heard only they can tell (this script shows that the sound card and the audio
# service are there). The serial is never printed.
set -uo pipefail

ADB="${ADB:-adb}"
die() { echo "ERROR: $*" >&2; exit 100; }

serial="${TAB_SERIAL:-}"
if [[ -z "$serial" ]]; then
    tabs=()
    while read -r s; do
        # </dev/null: adb hands its standard input to the remote command, which would read the
        # rest of the device list that this loop reads.
        [[ "$("$ADB" -s "$s" shell getprop ro.product.device 2>/dev/null </dev/null | tr -d '\r')" == J606L ]] && tabs+=("$s")
    done < <("$ADB" devices 2>/dev/null | awk 'NR > 1 && $2 == "device" { print $1 }')
    (( ${#tabs[@]} == 1 )) || die "${#tabs[@]} J606L devices on adb; connect one, or set TAB_SERIAL"
    serial="${tabs[0]}"
fi
sh_() { "$ADB" -s "$serial" shell "$@" 2>/dev/null </dev/null | tr -d '\r'; }
# A LineageOS build has no su (2026-11-29): what needs root is read as the shell user, and a
# read that fails counts as unreadable, never as zero.
if [[ -n "$(sh_ 'command -v su')" ]]; then root() { sh_ su 0 "$@"; }; else root() { sh_ "$@"; }; fi
readable() { sh_ "$1 >/dev/null 2>&1 && echo yes"; }   # "yes" when the shell can do $1

problems=0
report() {   # $1 = 0 (ok) or 1, $2 name, $3 detail
    if [[ "$1" == 0 ]]; then printf 'ok      %-16s %s\n' "$2" "$3"
    else printf 'PROBLEM %-16s %s\n' "$2" "$3"; problems=$((problems + 1)); fi
}

v="$(sh_ getprop sys.boot_completed)"
report "$([[ "$v" == 1 ]]; echo $?)" boot "sys.boot_completed=${v:-empty}"
[[ "$v" == 1 ]] || { echo "the boot has not completed (in recovery, or still starting): nothing more checked"; exit "$problems"; }

v="$(sh_ getprop ro.crypto.state)"
report "$([[ "$v" == encrypted ]]; echo $?)" encryption "ro.crypto.state=${v:-empty}, type $(sh_ getprop ro.crypto.type)"

v="$(sh_ dumpsys SurfaceFlinger | grep -m1 'GLES:' | sed 's/^ *//')"
report "$([[ "$v" == *Qualcomm*"Adreno (TM) 610"* ]]; echo $?)" gpu "${v:-no GLES line}"

input="$(sh_ dumpsys input)"
n="$(grep -c 'Sources:.*TOUCHSCREEN' <<<"$input")"
report "$( (( n >= 1 )); echo $?)" touch "$n touch screen device(s)"
n="$(grep -c 'Sources:.*STYLUS' <<<"$input")"
report "$( (( n >= 1 )); echo $?)" pen "$n stylus device(s)"

v="$(sh_ cmd wifi status | grep -m1 -i -E 'connected to|disconnected|disabled|not connected')"
report "$([[ "$v" == *"connected to"* && "$v" != *"not connected"* ]]; echo $?)" wifi "${v:-no status} (after the user picked a network)"

if [[ -n "$(readable 'cat /proc/asound/cards')" ]]; then
    cards="$(sh_ cat /proc/asound/cards | grep -c '^ *[0-9]')"
else cards=unreadable; fi
outputs="$(sh_ dumpsys media.audio_flinger | grep -c -E 'Output thread')"
hal="$(sh_ pidof android.hardware.audio.service)"
# Under enforcing the shell may not read /proc/asound (2026-11-30): then the audio service and
# AudioFlinger's outputs decide alone.
report "$( { [[ "$cards" == unreadable ]] || (( cards >= 1 )); } && (( outputs >= 1 )) && [[ -n "$hal" ]]; echo $?)" sound \
    "$cards sound card(s), $outputs output thread(s), audio service $([[ -n "$hal" ]] && echo running || echo missing); heard: ask the user"

bat="$(sh_ dumpsys battery)"
level="$(awk -F': ' '$1 ~ /^ *level$/ { print $2; exit }' <<<"$bat")"
mv="$(awk -F': ' '$1 ~ /^ *voltage$/ { print $2; exit }' <<<"$bat")"
# The device's own health service; a stand-in (the notebook's family ran one that always said
# 85 %) would report a made-up level that no other check here could tell from a real one.
hs="$(sh_ pidof android.hardware.health-service.qti)"
hs_text="health service $([[ -n "$hs" ]] && echo running || echo missing)"
# The shell may read the kernel's battery files only while SELinux is permissive. Under
# enforcing: the device's health service, a level of 1-100 and a cell voltage of 2.5-5 V.
if [[ -n "$(readable 'cat /sys/class/power_supply/battery/capacity')" ]]; then
    cap="$(sh_ cat /sys/class/power_supply/battery/capacity)"
    report "$([[ -n "$level" && "$level" == "$cap" && -n "$hs" ]]; echo $?)" battery \
        "dumpsys level ${level:-?}, kernel capacity ${cap:-?}, $hs_text"
else
    report "$([[ "$level" =~ ^[0-9]+$ && "$mv" =~ ^[0-9]+$ ]] && (( level >= 1 && level <= 100 && mv >= 2500 && mv <= 5000 )) && [[ -n "$hs" ]]; echo $?)" battery \
        "dumpsys level ${level:-?}, ${mv:-?} mV, $hs_text, kernel capacity unreadable"
fi

v="$(sh_ dumpsys media.camera | grep -m1 'Number of camera devices' | grep -o '[0-9]*$')"
report "$([[ "$v" == 2 ]]; echo $?)" camera "${v:-no} camera device(s)"

v="$(sh_ getenforce)"
report "$([[ "$v" == Enforcing ]]; echo $?)" selinux "${v:-?}"

crashes="$(sh_ logcat -b events -d | grep -E 'am_crash|am_anr')"
# am_crash: [user,pid,process name,flags,exception,...]; the process that crashed most often
worst="$(grep -o 'am_crash *: *\[[^]]*' <<<"$crashes" | awk -F',' '{ print $3 }' | sort | uniq -c | sort -rn \
         | awk 'NR == 1 { print $1, $2 }')"
worst_n="${worst%% *}"
ncrash="$(grep -c 'am_crash' <<<"$crashes")"; nanr="$(grep -c 'am_anr' <<<"$crashes")"
# Native crashes: the crash log can be read by the shell user; /data/tombstones only while
# SELinux lets it (permissive, or su).
native="$(sh_ logcat -b crash -d | grep -c 'Fatal signal')"
tl="$(root 'ls /data/tombstones; echo rc=$?')"    # the marker tells a failed listing from an empty one
if [[ "$tl" == *rc=0 ]]; then tomb="$(grep -c '^tombstone_[0-9]*$' <<<"$tl")"; else tomb=unreadable; fi
report "$( (( native == 0 && ${worst_n:-0} <= 1 )) && [[ "$tomb" == 0 || "$tomb" == unreadable ]]; echo $?)" crashes \
    "$ncrash app crash(es) (most often: ${worst:-none}), $nanr not responding, $native native crash(es) in the crash log, tombstones: $tomb"

echo "problems: $problems"
exit "$problems"
