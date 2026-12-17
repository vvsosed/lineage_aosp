#!/usr/bin/env bash
# Task 1: microG Services and Companion in the tablet's /product, with microG's arm64 libraries
# beside the APK (Android does not unpack a system app's libraries), the default permissions
# and the power exemption; Google Maps not in the tablet's image.
set -u
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
O="${1:-$AOSP_OUT/target/product/J606L}"
fails=0; fail() { echo "FAIL $*"; fails=$((fails+1)); }
for p in product/app/MicrogServicesPrebuilt/MicrogServicesPrebuilt.apk \
         product/app/MicrogCompanionPrebuilt/MicrogCompanionPrebuilt.apk \
         product/etc/default-permissions/local-google-apps.xml \
         product/etc/sysconfig/local-google-apps.xml; do
    [[ -f "$O/$p" ]] && echo "ok   $p" || fail "missing $p"
done
apk="$(ls "$AOSP_WORK"/apps/microg/com.google.android.gms-*.apk | grep -v -- '-hw\.apk' | sort -V | tail -n 1)"
want="$(python3 -I -c 'import sys, zipfile; print(sum(1 for n in zipfile.ZipFile(sys.argv[1]).namelist() if n.startswith("lib/arm64-v8a/") and n.endswith(".so")))' "$apk")"
have="$(ls "$O"/product/app/MicrogServicesPrebuilt/lib/arm64/*.so 2>/dev/null | wc -l)"
[[ "$have" == "$want" && "$want" -gt 0 ]] && echo "ok   lib/arm64: $have of $want" || fail "lib/arm64: $have, want $want"
[[ ! -e "$O/product/app/GoogleMapsPrebuilt" ]] && echo "ok   no GoogleMapsPrebuilt" || fail "GoogleMapsPrebuilt is in the tablet's image"
grep -q 'allow-in-power-save package="com.google.android.gms"' "$O/product/etc/sysconfig/local-google-apps.xml" 2>/dev/null \
    && echo "ok   power exemption" || fail "no power exemption for com.google.android.gms"
echo "failures: $fails"; exit "$fails"
