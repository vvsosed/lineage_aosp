#!/usr/bin/env bash
# The Lenovo tablet's Android Automotive product (lineage_J606L_car) as the build configures it,
# and the tablet's own product (lineage_J606L) unchanged. Reads the configuration only (Kati's
# product and board config; no Soong analysis, no build). On the host, from the project:
#   test-car-config.sh            one ok/FAIL line per check; exit code = failures
# BASELINE: J606L-config-baseline.txt beside this script, the tablet's dump taken before the
# car product existed (2026-12-01), with the folder names of 2026-12-15 put in by hand
# (device/lenovo -> device/arm64_tablet, device/local -> device/shared or device/vm). After a
# wanted change of the tablet's configuration, copy the new work/tab.txt over it.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
project="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
# The work folder must be one the build container sees at the same path: below ~/aosp/logs.
L="${TAB_CAR_LOGS:-$("$project/scripts/env_settings.py" AOSP_WORK)/logs/tab-car-config}"
W="$L/work"; rm -rf "$W"; mkdir -p "$W"
fail=0
ok()  { echo "ok    $*"; }
bad() { echo "FAIL  $*"; fail=$((fail + 1)); }
cd "$project"
# The device folders and the apps of the project into the tree, as build-aosp.sh does first:
# without device/shared/apps/google the tablet's microg.mk stops Kati ("microG is not in the
# tree"), and the tree has it only after a build that found the three APK files in ~/aosp/apps
# (not at all between the device folders' rename on 2026-12-15 and the first build after it).
scripts/container.sh bash -c "source $project/scripts/env.sh && AOSP_DEVICE=J606L_car install_project_device >/dev/null \
    && install_project_apps >/dev/null \
    && bash $here/dumpvars.sh lineage_J606L $W/tab.txt && bash $here/dumpvars.sh lineage_J606L_car $W/car.txt" > "$W/log" 2>&1
[[ -s "$W/car.txt" ]] || { tail -n 20 "$W/log"; cat "$W"/car.txt.err 2>/dev/null | tail -n 20; echo "FAIL  no configuration of lineage_J606L_car"; exit 1; }
cp "$W/car.txt" "$L/J606L_car-config.txt"

# ro.lineage.version and ro.lineage.display.version carry the day of the dump (24.0-20261201-...).
undate() { sed -E 's/^( *ro\.lineage\.(display\.)?version=[0-9.]+-)[0-9]{8}-/\1DATE-/' "$1"; }
if diff -q <(undate "$here/J606L-config-baseline.txt") <(undate "$W/tab.txt") >/dev/null; then ok "lineage_J606L: configuration identical to before"
else bad "lineage_J606L changed: $(diff <(undate "$here/J606L-config-baseline.txt") <(undate "$W/tab.txt") | grep '^[<>]' | head -5 | tr '\n' ' ')"; fi

val()  { grep -m1 "^$1=" "$W/car.txt" | cut -d= -f2-; }
has()  { awk -v k="$1:" -v w="$2" '$0 == k {in_=1; next} /^[^ ]/ {in_=0} in_ && $1 == w {f=1} END {exit !f}' "$W/car.txt"; }
hasre(){ awk -v k="$1:" -v re="$2" '$0 == k {in_=1; next} /^[^ ]/ {in_=0} in_ && $1 ~ re {f=1} END {exit !f}' "$W/car.txt"; }
is()   { [[ "$(val "$1")" == "$2" ]] && ok "$1=$2" || bad "$1='$(val "$1")', want '$2'"; }

is TARGET_DEVICE J606L_car
is PRODUCT_NAME lineage_J606L_car
is PRODUCT_CHARACTERISTICS automotive
is PRODUCT_IS_AUTOMOTIVE true
is TARGET_NO_TELEPHONY ""
for v in TARGET_KERNEL_SOURCE DEVICE_MANIFEST_FILE PRODUCT_SHIPPING_API_LEVEL; do
    t="$(grep -m1 "^$v=" "$W/tab.txt" | cut -d= -f2-)"; is "$v" "$t"
done
has PRODUCT_BUILD_PROP_OVERRIDES DeviceName=J606L && ok "ro.product.device stays J606L (DeviceName=J606L)" || bad "no DeviceName=J606L override"
# Car: the car product, its vehicle and the map card's apps
for p in CarLauncher CarSystemUI CarSettings android.hardware.automotive.vehicle@V4-default-service \
         android.hardware.automotive.audiocontrol-service.example android.hardware.broadcastradio-service.default \
         CarServiceOverlayLocal GoogleMapsPrebuilt MicrogServicesPrebuilt MicrogCompanionPrebuilt; do
    has PRODUCT_PACKAGES "$p" && ok "package $p" || bad "package $p missing"
done
has PRODUCT_PACKAGES HideCameraApps && bad "HideCameraApps in the image (no camera for apps)" || ok "camera service kept (no HideCameraApps)"
# The tablet's hardware and its phone part, unchanged
for p in audio_amplifier.j606l android.hardware.health-service.qti com.android.hardware.media.c2.ffmpeg \
         vendor.qti.hardware.display.composer-service android.hardware.camera.provider@2.4-service_64 \
         telephony-ext qti-telephony-utils ims-ext-common apns-conf.xml TeleService; do
    has PRODUCT_PACKAGES "$p" && ok "package $p" || bad "package $p missing"
done
hasre PRODUCT_COPY_FILES ':.*/permissions/android.hardware.telephony.gsm.xml$' && ok "feature telephony.gsm" || bad "feature telephony.gsm missing"
hasre PRODUCT_COPY_FILES ':.*/permissions/android.hardware.type.automotive.xml$' && ok "feature type.automotive" || bad "feature type.automotive missing"
hasre PRODUCT_COPY_FILES ':.*/permissions/android.hardware.screen.landscape.xml$' && ok "feature screen.landscape" || bad "feature screen.landscape missing"
hasre PRODUCT_COPY_FILES ':.*/permissions/android.software.activities_on_secondary_displays.xml$' && ok "feature activities_on_secondary_displays (map card)" || bad "feature activities_on_secondary_displays missing"
hasre PRODUCT_COPY_FILES '^frameworks/native/data/etc/car_core_hardware.xml:vendor/etc/permissions/car_core_hardware.xml$' && ok "car feature list (car_core_hardware.xml)" || bad "car_core_hardware.xml missing"
hasre PRODUCT_COPY_FILES ':.*/permissions/tablet_core_hardware.xml$' && bad "tablet_core_hardware.xml in the car image" || ok "no tablet_core_hardware.xml"
for f in NVTCapacitiveTouchScreen NVTCapacitivePen; do
    hasre PRODUCT_COPY_FILES "^device/arm64_tablet/J606L_car/.*:vendor/usr/idc/$f.idc$" && ok "$f.idc from J606L_car" || bad "$f.idc missing"
done
has PRODUCT_VENDOR_PROPERTIES ro.surface_flinger.primary_display_orientation=ORIENTATION_90 && ok "display turned to landscape" || bad "no primary_display_orientation=ORIENTATION_90"
has PRODUCT_PRODUCT_PROPERTIES debug.systembar.battery=1 && ok "battery level in the top bar" || bad "no debug.systembar.battery=1"
has BOARD_SEPOLICY_DIRS device/google_car/common/sepolicy && ok "car sepolicy" || bad "no device/google_car/common/sepolicy"
exit "$fail"
