#!/usr/bin/env bash
# The build output of lineage_J606L_car (reads only). On the host:
#   test-car-image.sh [OUT]      OUT: $AOSP_OUT/target/product/J606L_car
# Compares the vendor partition with the tablet's build ($AOSP_OUT/target/product/J606L): the
# car image must have every vendor file the tablet has, but the tablet's feature list.
# One ok/FAIL line per check; exit code = failures.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
O="${1:-$AOSP_OUT/target/product/J606L_car}"
TAB="${TAB_OUT:-$AOSP_OUT/target/product/J606L}"
fail=0
ok()  { echo "ok    $*"; }
bad() { echo "FAIL  $*"; fail=$((fail + 1)); }
prop() { grep -m1 -h "^$2=" "$O/$1" 2>/dev/null | cut -d= -f2-; }
want() { local v; v="$(prop "$1" "$2")"; [[ "$v" == "$3" ]] && ok "$1: $2=$3" || bad "$1: $2='$v', want '$3'"; }
there() { [[ -e "$O/$1" ]] && ok "$1" || bad "$1 missing"; }
absent() { [[ ! -e "$O/$1" ]] && ok "no $1" || bad "$1 is there"; }

for i in boot dtbo vbmeta vbmeta_system recovery system system_ext product vendor; do
    [[ -s "$O/$i.img" ]] && ok "$i.img" || bad "$i.img missing"
done
want vendor/build.prop ro.product.vendor.device J606L
want system/build.prop ro.product.system.device J606L
want vendor/build.prop ro.surface_flinger.primary_display_orientation ORIENTATION_90
want product/etc/build.prop debug.systembar.battery 1
# The cameras and the motion sensors turned with the display (patches frameworks/av/0001 and
# frameworks/native/0001; the same quarter turn as the display's ORIENTATION_90).
want product/etc/build.prop debug.camera.orientation_turn 90
want product/etc/build.prop debug.sensors.axes_turn 90
for l in "system/lib64/libsensorservice.so debug.sensors.axes_turn" "system/bin/cameraserver debug.camera.orientation_turn"; do
    set -- $l
    python3 -I -c 'import sys; sys.exit(0 if sys.argv[2].encode() in open(sys.argv[1], "rb").read() else 1)' "$O/$1" "$2" 2>/dev/null \
        && ok "$1 reads $2" || bad "$1 does not read $2"
done
c="$(grep -h -m1 '^ro.build.characteristics=' "$O"/system/build.prop "$O"/vendor/build.prop "$O"/product/etc/build.prop "$O"/odm/etc/build.prop 2>/dev/null | head -n1)"
[[ "$c" == ro.build.characteristics=automotive ]] && ok "$c" || bad "characteristics: '$c'"
h="$(grep -h -m1 '^ro.fw.mu.headless_system_user=' "$O"/system/build.prop "$O"/product/etc/build.prop "$O"/system_ext/etc/build.prop 2>/dev/null | head -n1)"
[[ "$h" == *=true ]] && ok "$h" || bad "headless system user: '$h'"

there system/etc/permissions/android.hardware.type.automotive.xml
there vendor/etc/permissions/car_core_hardware.xml
there vendor/etc/permissions/android.software.activities_on_secondary_displays.xml
there vendor/etc/permissions/android.hardware.screen.landscape.xml
there vendor/etc/permissions/android.hardware.telephony.gsm.xml
absent vendor/etc/permissions/tablet_core_hardware.xml
absent vendor/etc/permissions/handheld_core_hardware.xml
for f in NVTCapacitiveTouchScreen NVTCapacitivePen Vendor_beef_Product_dead; do
    grep -q -x 'touch.orientation = ORIENTATION_90' "$O/vendor/usr/idc/$f.idc" 2>/dev/null && ok "$f.idc turns touches" || bad "$f.idc"
done
# The tablet declared network location (tablet_core_hardware.xml); car_core_hardware.xml does not,
# and microG is still the network location provider.
there vendor/etc/permissions/android.hardware.location.network.xml
# Each default sound names a file of the image (the car product's Tethys.ogg is not in
# LineageOS's set: no notification sound at all). The value in effect is the one of the last
# partition init reads: product, then odm, vendor, system_ext, system.
for k in notification_sound:notifications alarm_alert:alarms ringtone:ringtones; do
    v=""; for f in product/etc/build.prop vendor/odm/etc/build.prop vendor/build.prop system_ext/etc/build.prop system/build.prop; do
        v="$(prop "$f" "ro.config.${k%%:*}")"; [[ -n "$v" ]] && break
    done
    [[ -n "$v" && ( -f "$O/product/media/audio/${k#*:}/$v" || -f "$O/system/media/audio/${k#*:}/$v" ) ]] \
        && ok "ro.config.${k%%:*}=$v is in the image" || bad "ro.config.${k%%:*}='$v' is not in media/audio/${k#*:}"
done
# The audio HAL and the speaker amplifiers get the display's rotation plus the turn
# (patches/frameworks/base/0007): the car's display stays at rotation 0.
want product/etc/build.prop debug.audio.rotation_turn 90
python3 -I -c 'import sys,zipfile; z=zipfile.ZipFile(sys.argv[1]); sys.exit(0 if any(sys.argv[2].encode() in z.read(n) for n in z.namelist() if n.endswith(".dex")) else 1)' \
    "$O/system/framework/services.jar" debug.audio.rotation_turn 2>/dev/null \
    && ok "services.jar reads debug.audio.rotation_turn" || bad "services.jar does not read debug.audio.rotation_turn"
# The switch to the Driver at boot is finished at once when every resumed activity is already
# idle (patches/frameworks/base/0008): without it "Android is starting..." stayed until a tap.
want product/etc/build.prop debug.wm.user_switch_idle_now 1
python3 -I -c 'import sys,zipfile; z=zipfile.ZipFile(sys.argv[1]); sys.exit(0 if any(sys.argv[2].encode() in z.read(n) for n in z.namelist() if n.endswith(".dex")) else 1)' \
    "$O/system/framework/services.jar" debug.wm.user_switch_idle_now 2>/dev/null \
    && ok "services.jar reads debug.wm.user_switch_idle_now" || bad "services.jar does not read debug.wm.user_switch_idle_now"
# The car's alert dialog in landscape with the custom panel below the message, not over it (the
# "Always allow" checkbox of the USB debugging dialog): this product's static framework overlay
# replaces AOSP's layout-car/car_alert_dialog.xml and comes after AOSP's car overlay (priority).
HOSTBIN="$AOSP_OUT/host/linux-x86/bin"
AAPT2="${AAPT2:-$HOSTBIN/aapt2}" IDMAP2="${IDMAP2:-$HOSTBIN/idmap2}"
rro="$O/product/overlay/J606LCarFrameworksOverlay.apk"
there product/overlay/J606LCarFrameworksOverlay.apk
if [[ -x "$AAPT2" && -x "$IDMAP2" ]]; then
    r="$(python3 -I "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/dialoglayout.py" "$AAPT2" "$rro" 2>&1)" \
        && ok "J606LCarFrameworksOverlay: the dialog's custom panel below its message, in a LinearLayout, the message shrinking first" \
        || bad "J606LCarFrameworksOverlay layout: $(grep -v '^ok' <<<"$r" | tr '\n' ' ' | cut -c1-200)"
    m="$("$AAPT2" dump xmltree --file AndroidManifest.xml "$rro" 2>/dev/null)"
    [[ "$m" =~ targetPackage\([^\)]*\)=\"android\" && "$m" =~ isStatic\([^\)]*\)=true ]] \
        && [[ "$m" =~ priority\([^\)]*\)=([1-9][0-9]*) ]] \
        && ok "J606LCarFrameworksOverlay: static, for android, priority ${BASH_REMATCH[1]}" \
        || bad "J606LCarFrameworksOverlay: not a static overlay of android with a priority above 0"
    # What it replaces in the framework: the dialog layout only (car-resource-common, linked in for
    # the dimensions, also holds colours of the framework's names).
    idm="$(mktemp -d)"
    "$IDMAP2" create --target-apk-path "$O/system/framework/framework-res.apk" --overlay-apk-path "$rro" \
        --idmap-path "$idm/o.idmap" --policy public --policy product --policy signature > /dev/null 2>&1
    mapped="$("$IDMAP2" dump --idmap-path "$idm/o.idmap" 2>/dev/null | sed -n -E 's/^ *0x01[0-9a-f]{6} -> 0x[0-9a-f]+ \(([^ ]+) -> .*/\1/p' | sort | tr '\n' ' ')"
    rm -rf "$idm"
    [[ "$mapped" == "layout/car_alert_dialog " ]] && ok "J606LCarFrameworksOverlay replaces layout/car_alert_dialog only" \
        || bad "J606LCarFrameworksOverlay replaces: '${mapped% }'"
else bad "no aapt2 or idmap2 in $HOSTBIN: the overlay's layout, manifest and resources not checked"; fi
# ... and the amplifier library sends the speakers' arrangement again at every start of the
# speakers (their DSP starts each playback in the portrait arrangement).
python3 -I -c 'import sys; sys.exit(0 if sys.argv[2].encode() in open(sys.argv[1], "rb").read() else 1)' \
    "$O/vendor/lib64/hw/audio_amplifier.j606l.so" "speaker arrangement" 2>/dev/null \
    && ok "audio_amplifier.j606l.so sends the arrangement at every start" || bad "audio_amplifier.j606l.so is the old one"
for a in CarLauncher CarSystemUI CarSettings TeleService; do
    [[ -n "$(find "$O"/system "$O"/system_ext "$O"/product -name "$a.apk" -print -quit 2>/dev/null)" ]] && ok "app $a" || bad "app $a missing"
done
there product/app/GoogleMapsPrebuilt/GoogleMapsPrebuilt.apk
# The tablet's camera, gallery and voice recorder (LineageOS's apps, which common_car.mk leaves
# out), each with the runtime permissions it holds from its first start.
for a in Aperture:aperture:org.lineageos.aperture Glimpse:glimpse:org.lineageos.glimpse Recorder:recorder:org.lineageos.recorder; do
    IFS=: read -r app short pkg <<<"$a"
    there "product/app/$app/$app.apk"
    grep -q "package=\"$pkg\"" "$O/product/etc/default-permissions/J606L_car-$short.xml" 2>/dev/null \
        && ok "default permissions of $pkg" || bad "default permissions of $pkg missing"
done
[[ -n "$(find "$O/product/app/MicrogServicesPrebuilt/lib/arm64" -name '*.so' -print -quit 2>/dev/null)" ]] && ok "microG's arm64 libraries" || bad "microG's arm64 libraries missing"
[[ -z "$(find "$O"/system "$O"/system_ext "$O"/product -name 'CarMapsPlaceholder*' -print -quit 2>/dev/null)" ]] && ok "no maps placeholder" || bad "maps placeholder in the image"
there vendor/bin/hw/android.hardware.automotive.vehicle@V4-default-service
there vendor/bin/hw/android.hardware.automotive.audiocontrol-service.example
there vendor/bin/hw/android.hardware.broadcastradio-service.default

# The system partition names the tablet, as on the tablet's build (car_generic_system.mk would
# make it Android/car_generic/generic): microG's device check sees these.
for kv in ro.product.system.brand=Lenovo ro.product.system.manufacturer=LENOVO "ro.product.system.model=Lenovo TB-J606L" ro.product.system.device=J606L; do
    grep -q -x -F "$kv" "$O/system/build.prop" && ok "system/build.prop: $kv" || bad "system/build.prop: no $kv ($(grep "^${kv%%=*}=" "$O/system/build.prop"))"
done
grep -q -E '^ro\.system\.build\.fingerprint=Lenovo/lineage_J606L_car/J606L:' "$O/system/build.prop" && ok "system fingerprint names Lenovo and J606L" \
    || bad "system fingerprint: $(grep '^ro.system.build.fingerprint=' "$O/system/build.prop")"

# services.jar is not optimized by R8 (SYSTEM_OPTIMIZE_JAVA): R8 does not see the car's jars
# after it on the system server's classpath and turned the default method flushLog() of
# LaunchParamsController$LaunchParamsModifier, which the car's CarLaunchParamsModifier inherits,
# into an abstract one: the system server died at its first activity start (boot loop of the
# first install, 2026-12-01).
dexdump=$AOSP_OUT/host/linux-x86/bin/dexdump; dx="$(mktemp -d)"
python3 -I -c 'import sys,zipfile; z=zipfile.ZipFile(sys.argv[1]); [z.extract(n,sys.argv[2]) for n in z.namelist() if n.startswith("classes") and n.endswith(".dex")]' "$O/system/framework/services.jar" "$dx" 2>/dev/null
acc="$(for d in "$dx"/*.dex; do "$dexdump" -d "$d" 2>/dev/null | awk "/Class descriptor  : 'Lcom\/android\/server\/wm\/LaunchParamsController\\\$LaunchParamsModifier;'/{p=1} p&&/name.*'flushLog'/{getline; getline; print; exit}"; done)"
rm -rf "$dx"
[[ "$acc" == *PUBLIC* && "$acc" != *ABSTRACT* ]] && ok "services.jar: LaunchParamsModifier.flushLog keeps its default body" \
    || bad "services.jar: LaunchParamsModifier.flushLog is '${acc:-not found}' (R8 optimization of services.jar)"

# The tablet's property files (device/arm64_tablet/J606L/*.prop): the build reads them from the
# folder of the board configuration (TARGET_DEVICE_DIR), which for the car is J606L_car, so the
# car's board names them. Every line of each must be in the car's matching build.prop.
REPO="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
for pair in vendor.prop:vendor/build.prop odm.prop:vendor/odm/etc/build.prop product.prop:product/etc/build.prop system_ext.prop:system_ext/etc/build.prop; do
    src="$REPO/device/arm64_tablet/J606L/${pair%%:*}" dst="$O/${pair#*:}"
    lines="$(grep -E '^[^#[:space:]][^=]*=' "$src" | sed -e 's/[[:space:]]*$//' -e 's/^\([^=?]*\)?=/\1=/')"
    miss="$(grep -v -x -F -f "$dst" <<<"$lines" 2>/dev/null)"
    [[ -f "$dst" && -z "$miss" ]] && ok "${pair%%:*}: all $(grep -c . <<<"$lines") lines in ${pair#*:}" \
        || bad "${pair%%:*}: $(grep -c . <<<"$miss") of $(grep -c . <<<"$lines") lines missing from ${pair#*:}: $(head -3 <<<"$miss" | tr '\n' ' ')"
done
cmp -s "$TAB/android-info.txt" "$O/android-info.txt" && ok "android-info.txt as the tablet's ($(cat "$O/android-info.txt"))" \
    || bad "android-info.txt differs: car '$(cat "$O/android-info.txt" 2>/dev/null)', tablet '$(cat "$TAB/android-info.txt" 2>/dev/null)'"
# Every property of the tablet's build has the same effective value in the car's build (init's
# load order: a later partition overrides an earlier one), but the build's own names and dates
# and these, which the car product changes on purpose:
#   ro.build.characteristics                  automotive, not tablet
#   ro.config.alarm_alert, notification_sound the car product's sounds; the tablet's come from
#   media.recorder.show_manufacturer_and_model,  LineageOS's common_mobile.mk, as do these two
#   ro.lineagelegal.url
#   ro.lineage.device                         the name of the device folder (J606L_car)
allowed='^(ro\.build\.characteristics|ro\.config\.(alarm_alert|notification_sound)|media\.recorder\.show_manufacturer_and_model|ro\.lineagelegal\.url|ro\.lineage\.device):'
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if diffs="$(python3 -I "$here/effprops.py" "$TAB" "$O")"; then
    miss="$(grep -v -E "$allowed" <<<"$diffs" | grep .)"
    [[ -z "$miss" ]] && ok "every property of the tablet's build has its value ($(grep -c . <<<"$diffs") deliberate differences)" \
        || bad "$(grep -c . <<<"$miss") properties of the tablet's build missing or different: $(head -4 <<<"$miss" | tr '\n' ';')"
else bad "effprops.py failed"; fi

# Every vendor file of the tablet's build is in the car build with the same content (vendorcmp.py
# has the exceptions), but the two feature lists: the car's own (car_core_hardware.xml) replaces
# tablet_core_hardware.xml and handheld_core_hardware.xml (full_base_telephony.mk, which the car
# product does not inherit), the Lenovo pen's input file, turned with the display (checked above), and
# the amplifier library of 2026-12-01 (speaker arrangement at every start) until the tablet product
# is built with it too.
OBJCOPY="$(ls -d "$AOSP_SRC"/prebuilts/clang/host/linux-x86/clang-r*/bin/llvm-objcopy 2>/dev/null | tail -1)"
if [[ -d "$TAB/vendor" && -x "$OBJCOPY" ]]; then
    res="$(python3 -I "$here/vendorcmp.py" "$TAB" "$O" "$OBJCOPY" 2>&1 \
           | grep -v -x -e 'missing: etc/permissions/tablet_core_hardware.xml' -e 'missing: etc/permissions/handheld_core_hardware.xml' \
               -e 'different: usr/idc/Vendor_beef_Product_dead.idc' \
               -e 'different: lib64/hw/audio_amplifier.j606l.so' -e 'different: lib/hw/audio_amplifier.j606l.so')"
    probs="$(grep -v -E '^[0-9]+ vendor files compared' <<<"$res" | grep .)"
    [[ -z "$probs" ]] && ok "vendor: $(grep -E '^[0-9]+ vendor files compared' <<<"$res" | cut -d, -f1), all the tablet's" \
        || bad "vendor: $(grep -c . <<<"$probs") problems: $(head -4 <<<"$probs" | tr '\n' ';')"
else bad "no tablet build at $TAB or no llvm-objcopy to compare with"; fi
exit "$fail"
