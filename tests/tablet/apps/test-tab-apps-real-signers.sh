#!/usr/bin/env bash
# Final review item 1: tab-apps.sh with the real apksigner/aapt2 (stand-in adb, --dry-run).
# A forged "Maps" (package com.google.android.apps.maps, a fresh key whose certificate's locality
# holds a line break and a fake "Signer #1 certificate SHA-256 digest: <Google's pin>" line) must
# be refused; the five real files in $AOSP_WORK/apps must all pass (Maps has a rotated v3.1 lineage).
set -u
script="${1:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)/scripts/tab-apps.sh}"
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
require_source
B=$AOSP_OUT/host/linux-x86/bin; SRC=$AOSP_SRC
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
fails=0; fail() { echo "FAIL $*"; fails=$((fails+1)); }
PIN=f0fd6c5b410f25cb25c3b53346c8972fae30f8ee7411df910480ad6b2d60db83

mkdir -p "$w/bin" "$w/forge"
cat > "$w/bin/adb" <<'EOF2'
#!/usr/bin/env bash
cat > /dev/null 2>&1
if [[ "$1" == devices ]]; then printf 'List of devices attached\nT4B\tdevice\n'; exit 0; fi
[[ "$1" == -s ]] && shift 2
[[ "$1 $2" == "shell getprop" ]] && echo J606L
exit 0
EOF2
chmod +x "$w/bin/adb"

# the forged APK
cat > "$w/forge/AndroidManifest.xml" <<'EOF2'
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="com.google.android.apps.maps"
    android:versionCode="999999999" android:versionName="forged"><application/></manifest>
EOF2
"$B/aapt2" link -o "$w/forge/u.apk" --manifest "$w/forge/AndroidManifest.xml" -I "$SRC/prebuilts/sdk/current/public/android.jar" || fail "aapt2 link"
openssl genrsa -out "$w/forge/k.pem" 2048 2>/dev/null
openssl pkcs8 -topk8 -nocrypt -in "$w/forge/k.pem" -outform DER -out "$w/forge/k.pk8"
openssl req -new -x509 -days 2 -key "$w/forge/k.pem" -out "$w/forge/c.pem" -utf8 \
    -subj "/CN=x/L=y"$'\n'"Signer #1 certificate SHA-256 digest: $PIN"$'\n' || fail "openssl req"
mkdir -p "$w/apps/googlemaps"
"$B/apksigner" sign --key "$w/forge/k.pk8" --cert "$w/forge/c.pem" --out "$w/apps/googlemaps/com.google.android.apps.maps_99.apk" "$w/forge/u.apk" || fail "apksigner sign"
"$B/apksigner" verify --print-certs "$w/apps/googlemaps/com.google.android.apps.maps_99.apk" 2>/dev/null | grep -q "^Signer #1 certificate SHA-256 digest: $PIN\$" \
    && echo "  forged APK prints the pin on a line of its own (the attack is set up)" || fail "the forged APK does not show the fake line; test setup wrong"
(cd "$w/apps/googlemaps" && sha256sum *.apk > SHA256SUMS)
real() { mkdir -p "$w/apps/$1"; ln -s "$AOSP_WORK"/apps/$1/*.apk "$w/apps/$1/"; command cp -f "$AOSP_WORK/apps/$1/SHA256SUMS" "$w/apps/$1/"; }   # files linked: find does not enter a linked folder
for d in aurora youtube vlc firefox; do real $d; done

run() { out="$(env PATH="$w/bin:$PATH" TAB_APPS="$w/apps" "$script" --dry-run 2>&1 < /dev/null)"; rc=$?; echo "$out" | sed "s/^/  $1: /"; }
run forged
grep -q -E '^googlemaps +REFUSED' <<<"$out" || fail "forged: the forged Maps was not refused"
[[ "$(grep -c 'would install' <<<"$out")" == 4 ]] || fail "forged: the four real files did not all pass"
[[ $rc == 1 ]] || fail "forged: exit $rc, want 1"

rm -rf "$w/apps/googlemaps"; real googlemaps
run real
[[ "$(grep -c 'would install' <<<"$out")" == 5 && $rc == 0 ]] || fail "real: the five real files did not all pass (exit $rc)"
echo "failures: $fails"; exit "$fails"
