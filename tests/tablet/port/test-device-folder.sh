#!/usr/bin/env bash
# Structural checks of device/arm64_tablet/J606L that need no build (Task 4's build is the real one).
set -u
d="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)/device/arm64_tablet/J606L"
fails=0
fail() { echo "FAIL $*"; fails=$((fails+1)); }

# 1. The product: AndroidProducts.mk names lineage_J606L.mk, which sets the names.
grep -q 'lineage_J606L.mk' "$d/AndroidProducts.mk" || fail "AndroidProducts.mk does not name lineage_J606L.mk"
for v in 'PRODUCT_NAME := lineage_J606L' 'PRODUCT_DEVICE := J606L' 'full_base_telephony.mk' 'common_full_tablet.mk'; do
    grep -q -F "$v" "$d/lineage_J606L.mk" || fail "lineage_J606L.mk lacks '$v'"
done

# 2. Every $(LOCAL_PATH)/FILE that device.mk copies exists.
while read -r src; do
    [[ -f "$d/$src" ]] || fail "device.mk copies missing file $src"
done < <(grep -o '[^/]\$(LOCAL_PATH)/[^: ]*' "$d/device.mk" | cut -c2- | sed 's|\$(LOCAL_PATH)/||' | sort -u)

# 3. Device-local packages named in device.mk have a module in the folder.
for m in audio_amplifier.j606l init.j606l.drm.rc init.j606l.perf.rc liboemcrypto-vacio.so libpowermode-ext-j606l \
         CarrierConfigOverlay TelephonyOverlay FrameworksOverlay firmware_wlan_mac.bin_symlink; do
    grep -r -q --include=Android.bp "name: \"$m\"" "$d" || fail "no Android.bp module $m"
done

# 4. The kernel and device tree lines of the brief.
for v in 'TARGET_KERNEL_SOURCE := kernel/lenovo/sm6115' \
         'TARGET_KERNEL_CONFIG := vendor/bengal-perf_defconfig vendor/ext_config/j606f.config' \
         'BOARD_KERNEL_IMAGE_NAME := Image.gz' 'BOARD_RAMDISK_USE_LZ4 := true' \
         'BOARD_PREBUILT_DTBIMAGE_DIR := vendor/lenovo/J606L/prebuilt/dtb' \
         'BOARD_PREBUILT_DTBOIMAGE := vendor/lenovo/J606L/prebuilt/dtbo.img' \
         'aw88258_4pa_dlkm.ko:audio_aw88258_4pa.ko' 'wlan.ko:qca_cld3_wlan.ko' \
         'ENABLE_VENDOR_RIL_SERVICE := true' 'BOARD_USES_LEGACY_IMS_SEPOLICY := true' \
         'ifeq ($(J606L_SELINUX_PERMISSIVE),true)' 'include vendor/lenovo/J606L/BoardConfigVendor.mk'; do
    grep -q -F "$v" "$d/BoardConfig.mk" || fail "BoardConfig.mk lacks '$v'"
done
for v in TARGET_FORCE_PREBUILT_KERNEL TARGET_PREBUILT_KERNEL BOARD_KERNEL_SEPARATED_DTBO TARGET_KERNEL_NO_GCC; do
    grep -q "^$v" "$d/BoardConfig.mk" && fail "BoardConfig.mk sets $v"
done
for v in 'ro.bpf.kver_override=5.10.239' 'PRODUCT_SHIPPING_API_LEVEL := 29' 'telephony-ext' \
         'vendor/lenovo/J606L/J606L-vendor.mk' 'android.hardware.telephony.gsm.xml'; do
    grep -q -F "$v" "$d/device.mk" || fail "device.mk lacks '$v'"
done
for v in PRODUCT_ENABLE_UFFD_GC PRODUCT_IGNORE_ALL_ANDROIDMK PRODUCT_SOURCE_ROOT_DIRS; do
    grep -q "^$v" "$d/device.mk" && fail "device.mk sets $v"
done

# 5. The radio: properties, manifest, overlay values.
grep -q '^ro.radio.noril' "$d/vendor.prop" && fail "vendor.prop still says noril"
grep -q '^persist.radio.multisim.config=ssss' "$d/vendor.prop" || fail "vendor.prop lacks the single-SIM setting"
python3 -I - "$d/manifest.xml" <<'EOF' || fail "manifest radio entries"
import sys, xml.etree.ElementTree as ET
r = ET.parse(sys.argv[1]).getroot()
names = {h.findtext('name') for h in r.iter('hal')}
need = {'android.hardware.radio', 'android.hardware.radio.config', 'vendor.qti.hardware.radio.ims', 'vendor.qti.imsrtpservice'}
sys.exit(0 if need <= names else f'missing {need - names}')
EOF
grep -q 'config_voice_capable">false' "$d/rro_overlays/FrameworksOverlay/res/values/config.xml" || fail "voice_capable"
grep -q 'config_sms_capable' "$d/rro_overlays/FrameworksOverlay/res/values/config.xml" && fail "sms_capable still overridden"

# 6. Every XML file parses; comments are English; no J606F path outside attribution and the kernel fragment.
while read -r f; do python3 -I -c 'import sys, xml.etree.ElementTree as E; E.parse(sys.argv[1])' "$f" 2>/dev/null || fail "XML $f"; done < <(find "$d" -name '*.xml')
es="$(grep -rn -I -E '\b(los|las|del|que|con|sin|para|una|solo|tambien|cuando|desde|porque|pantalla|teclas|tactil|bateria|calibracion|fichero)\b' "$d" \
      --exclude=proprietary-files.txt --exclude-dir=CarrierConfigOverlay | grep -v 'SecureBuffer-conservar')"
[[ -z "$es" ]] || fail "Spanish left: $es"
j="$(grep -rn -I 'J606F\|j606f' "$d" --exclude=proprietary-files.txt | grep -v -i -E 'TB-J606F\) native port|the J606F|J606F_GSI|j606f\.config|device/lenovo/J606F \(|J606F tree|the J606F.s')"
[[ -z "$j" ]] || fail "J606F references: $j"

echo "failures: $fails"
exit $fails
