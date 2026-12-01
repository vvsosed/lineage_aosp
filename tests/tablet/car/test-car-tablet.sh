#!/usr/bin/env bash
# The tablet running lineage_J606L_car (reads only; one screenshot of the screen as it is).
#   test-car-tablet.sh OUTDIR     one ok/FAIL line per check, INFO lines; exit code = failures
# Serial: TAB_SERIAL or the one J606L on adb (it reports ro.product.device=J606L).
set -uo pipefail
exec < /dev/null   # adb hands its standard input to the device
D="${1:?usage: test-car-tablet.sh OUTDIR}"; mkdir -p "$D"
S="${TAB_SERIAL:-}"
if [[ -z "$S" ]]; then
    for s in $(adb devices | awk 'NR > 1 && $2 == "device" { print $1 }'); do
        [[ "$(adb -s "$s" shell getprop ro.product.device </dev/null | tr -d '\r')" == J606L ]] && S="$s"
    done
fi
[[ -n "$S" ]] || { echo "no J606L on adb"; exit 100; }
sh() { adb -s "$S" shell "$@" 2>&1 | tr -d '\r'; }
fail=0
ok()   { echo "ok    $*"; }
bad()  { echo "FAIL  $*" | sed "s/$S/SERIAL/g"; fail=$((fail + 1)); }
info() { echo "INFO  $*" | sed "s/$S/SERIAL/g"; }
eq()   { [[ "$2" == "$3" ]] && ok "$1: $2" || bad "$1: '$2', want '$3'"; }

eq "boot completed" "$(sh getprop sys.boot_completed)" 1
eq "characteristics" "$(sh getprop ro.build.characteristics)" automotive
eq "headless system user" "$(sh getprop ro.fw.mu.headless_system_user)" true
for f in android.hardware.type.automotive android.hardware.telephony android.hardware.touchscreen \
         android.software.input_methods android.software.activities_on_secondary_displays; do
    [[ "$(sh pm has-feature $f)" == true ]] && ok "feature $f" || bad "feature $f missing"
done
eq "current user" "$(sh am get-current-user)" 10
d="$(sh dumpsys window displays | grep -o -E 'cur=[0-9]+x[0-9]+' | head -n1)"; eq "display size" "$d" cur=2000x1200
r="$(sh dumpsys window displays | grep -o -E 'mRotation=ROTATION_[0-9]+' | head -n1)"; eq "rotation" "$r" mRotation=ROTATION_0
g="$(sh dumpsys SurfaceFlinger | grep -m1 'GLES:')"; [[ "$g" == *Adreno* ]] && ok "${g# }" || bad "GLES: $g"
t="$(sh dumpsys input | awk '/NVTCapacitiveTouchScreen/ {f=1} f && /InputDeviceOrientation/ {print $2; exit}')"
info "touchscreen orientation: ${t:-not printed}"
# Both cameras report their orientation for the landscape device (frameworks/av/0001): the HAL
# says back 90 and front 270, which is the portrait panel's.
co="$(sh dumpsys media.camera | awk '/android.lens.facing \(/ {getline; gsub(/[][ ]/, ""); f=$0} /android.sensor.orientation \(/ {getline; gsub(/[][ ]/, ""); print f "=" $0}' | sort -u | tr '\n' ' ')"
eq "camera orientations" "${co% }" "BACK=0 FRONT=0"
# A default notification sound for the Driver (Tethys.ogg of the car product is not in the image).
ns="$(sh settings get --user 10 system notification_sound)"
[[ -n "$ns" && "$ns" != null ]] && ok "notification sound: ${ns%%\?*}" || bad "no notification sound for user 10"
eq "network location feature" "$(sh pm list features | grep -c -x 'feature:android.hardware.location.network')" 1
# The speakers' arrangement can be read only while they play (the driver reports spin_0 when
# the read from the DSP fails): test-car-speakers.sh, with adb root.
for s in car_service android.hardware.automotive.vehicle.IVehicle/default android.hardware.automotive.audiocontrol.IAudioControl/default; do
    [[ "$(sh service check "$s")" == *": found"* ]] && ok "service $s" || bad "service $s not found"
done
m="$(sh dumpsys activity containers | grep -m1 -E 'com.google.android.apps.maps')"
[[ "$m" == *MULTI-WINDOW* || "$m" == *multi-window* ]] && ok "Maps in the map card (multi-window)" || bad "Maps task: ${m:-none}"
lvl="$(sh dumpsys battery | awk '/^  level:/ {print $2}')"; [[ -n "$lvl" ]] && ok "battery $lvl %" || bad "no battery level"
info "SIM: $(sh getprop gsm.sim.state) / operator count: $(sh getprop gsm.operator.alpha | tr ',' '\n' | grep -c .)"
info "service state: $(sh dumpsys telephony.registry | grep -m1 -o -E 'mVoiceRegState=[A-Z_()0-9]+|mDataRegState=[A-Z_()0-9]+' | tr '\n' ' ')"
info "Wi-Fi: $(sh cmd wifi status | head -n1)"
[[ -n "$(sh pidof audioserver)" ]] && ok "audioserver runs" || bad "no audioserver"
c="$(sh logcat -b crash -d | grep -v 'adbd service requested' | grep -c -E 'FATAL EXCEPTION|Fatal signal')"
(( c == 0 )) && ok "no crash in the crash log" || bad "$c crashes in the crash log: $(sh logcat -b crash -d | grep -E '^.*(Process: |Cmdline: |>>> )' | head -4 | tr '\n' ' ')"
a="$(sh logcat -d | grep -v 'adbd service requested' | grep -E 'avc: +denied +\{' | grep -o -E 'scontext=u:r:[a-z_0-9]+' | sort | uniq -c | sort -rn | head -6 | tr '\n' ' ')"
info "SELinux refusals in logcat by domain: ${a:-none}"
adb -s "$S" exec-out screencap -p > "$D/screen.png" 2>/dev/null && info "screenshot $D/screen.png"
exit "$fail"
