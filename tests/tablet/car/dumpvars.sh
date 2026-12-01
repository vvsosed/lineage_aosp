#!/usr/bin/env bash
# Product configuration of a LineageOS product, as Kati sees it (no Soong analysis, no build).
# Inside the build container:  scripts/container.sh bash TESTS/dumpvars.sh PRODUCT OUTFILE
# PRODUCT: lineage_J606L or lineage_J606L_car. One VAR='value' line per variable, lists sorted
# one word per line under it, so two dumps can be compared with diff.
set -eo pipefail
P="${1:?usage: dumpvars.sh PRODUCT OUTFILE}"; OUT="${2:?usage: dumpvars.sh PRODUCT OUTFILE}"
cd "$AOSP_SRC"
source vendor/lineage/vars/aosp_target_release
export TARGET_PRODUCT="$P" TARGET_RELEASE="$aosp_target_release" TARGET_BUILD_VARIANT=userdebug
export LINEAGE_BUILD="${P#lineage_}"
vars="TARGET_DEVICE PRODUCT_DEVICE PRODUCT_NAME PRODUCT_MODEL PRODUCT_CHARACTERISTICS PRODUCT_IS_AUTOMOTIVE
 TARGET_NO_TELEPHONY PRODUCT_PACKAGES PRODUCT_PACKAGES_DEBUG PRODUCT_COPY_FILES PRODUCT_VENDOR_PROPERTIES
 PRODUCT_PRODUCT_PROPERTIES PRODUCT_SYSTEM_PROPERTIES PRODUCT_SYSTEM_EXT_PROPERTIES PRODUCT_ODM_PROPERTIES
 PRODUCT_SOONG_NAMESPACES BOARD_SEPOLICY_DIRS PRODUCT_PACKAGE_OVERLAYS DEVICE_PACKAGE_OVERLAYS
 PRODUCT_BOOT_JARS PRODUCT_ENFORCE_RRO_TARGETS DEVICE_MANIFEST_FILE DEVICE_MATRIX_FILE
 TARGET_KERNEL_SOURCE TARGET_KERNEL_CONFIG BOARD_KERNEL_CMDLINE PRODUCT_BUILD_PROP_OVERRIDES
 TARGET_SCREEN_WIDTH TARGET_SCREEN_HEIGHT PRODUCT_SHIPPING_API_LEVEL TARGET_OTA_ASSERT_DEVICE"
build/soong/soong_ui.bash --dumpvars-mode --vars="$(echo $vars)" > "$OUT.raw" 2> "$OUT.err"
python3 -I - "$OUT.raw" > "$OUT" <<'PY'
import shlex, sys
for line in open(sys.argv[1]):
    k, _, v = line.rstrip("\n").partition("=")
    words = shlex.split(v)[0].split() if v else []
    if len(words) > 1:
        print(k + ":")
        for w in sorted(words): print("    " + w)
    else:
        print("%s=%s" % (k, words[0] if words else ""))
PY
rm -f "$OUT.raw"
echo "$(grep -c . "$OUT") lines in $OUT"
