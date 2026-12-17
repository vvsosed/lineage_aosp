#!/usr/bin/env bash
# Task 7: Lenovo's libsdmextension.so (S320435, Android 11) was built with sizeof(sdm::Layer) =
# 3,304 bytes; this tree's display HAL has 6,104 (LayerRequest gained a ColorMetaData of 2,804
# bytes). Its strategy fills HWLayersInfo::hw_layers with Layers of its own size, and the core
# crashed in HWDeviceDRM::Registry::Register at every first frame (2026-11-29, 52 crashes in
# 4.5 minutes). The library must not be in the image, and nothing may need it. Reads only.
#   test-no-sdm-extension.sh [PRODUCT_OUT]
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
require_source
P="${1:-$AOSP_OUT/target/product/J606L}"
fail=0
for f in vendor/lib64/libsdmextension.so vendor/lib/libsdmextension.so; do
  [[ -e "$P/$f" ]] && { echo "FAIL: $f is in the image"; fail=$((fail+1)); }
done
V=$AOSP_SRC/vendor/lenovo/J606L
grep -q -w 'libsdmextension' "$V/J606L-vendor.mk" && { echo "FAIL: J606L-vendor.mk still installs it"; fail=$((fail+1)); }
while IFS= read -r -d '' f; do
  readelf -d -W "$f" 2>/dev/null | grep -q 'NEEDED.*\[libsdmextension\.so\]' && { echo "FAIL: ${f#$P/} needs it"; fail=$((fail+1)); }
done < <(find "$P/vendor" "$P/odm" -type f -name '*.so' -print0 2>/dev/null)
[[ -e "$P/vendor/lib64/libsdmcore.so" ]] || { echo "FAIL: no libsdmcore.so"; fail=$((fail+1)); }
echo "failures: $fail"
exit $(( fail > 0 ))
