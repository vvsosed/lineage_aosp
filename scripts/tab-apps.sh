#!/usr/bin/env bash
# Installs Aurora Store, Google Maps, YouTube, VLC and Firefox on the Lenovo Tab P11 LTE over adb,
# as ordinary apps (they need microG, which is part of the tablet's image). Host side.
#
#   scripts/tab-apps.sh [--dry-run]     the one adb device whose ro.product.device is J606L
#   TAB_SERIAL=... scripts/tab-apps.sh
#
# The files are in $TAB_APPS/<app>/ (default $AOSP_WORK/apps), each folder with a SHA256SUMS; never
# in git. Per app the newest *.apk by version sort is taken, and it is installed only when its
# checksum is in SHA256SUMS, its package is the app's, and one of its signing certificates has the
# SHA-256 pinned below (the maker's: Maps and YouTube come from a mirror). An app whose installed
# version is the same or newer (Aurora Store updates them) is left alone. `adb install -r` only:
# nothing is uninstalled or cleared. One line per app; the exit code is the number of apps refused
# or failed. The serial is never printed.
set -uo pipefail
exec < /dev/null   # adb passes its standard input to the device

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$here/env.sh"
ADB="${ADB:-adb}"
TAB_APPS="${TAB_APPS:-$AOSP_WORK/apps}"
APKSIGNER_JAR="${APKSIGNER_JAR:-$AOSP_OUT/host/linux-x86/framework/apksigner.jar}"
# The verified signers of an APK, "<scheme> <sha256>" per line (scripts/apk-signers.java, which
# says why apksigner's printed text is not used). APK_SIGNERS replaces it in the tests.
apk_signers() {
    if [[ -n "${APK_SIGNERS:-}" ]]; then "$APK_SIGNERS" "$1"
    else java -cp "$APKSIGNER_JAR" "$here/apk-signers.java" "$1"; fi
}
AAPT2="${AAPT2:-$AOSP_OUT/host/linux-x86/bin/aapt2}"
die() { echo "ERROR: $*" >&2; exit 100; }

dry=0
case "${1:-}" in
    "") ;;
    --dry-run) dry=1 ;;
    *) die "usage: $0 [--dry-run]" ;;
esac

# folder, package, SHA-256 of the maker's signing certificate. Order: Aurora Store first, so that
# it is there for the user even if a later install fails.
#   aurora      Aurora Store (gitlab.com/AuroraOSS/AuroraStore releases); = its README
#   googlemaps  Google Maps (APKMirror); Google's certificate, the original signer of its lineage
#   youtube     YouTube (APKMirror, the single "universal nodpi" APK); Google's YouTube certificate
#   vlc         VLC (get.videolan.org, arm64-v8a); the same in 3.6.5 and 3.7.1
#   firefox     Firefox (archive.mozilla.org, arm64-v8a); = accounts.firefox.com's assetlinks.json
APPS=(
    "aurora     com.aurora.store             4c626157ad02bda3401a7263555f68a79663fc3e13a4d4369a12570941aa280f"
    "googlemaps com.google.android.apps.maps f0fd6c5b410f25cb25c3b53346c8972fae30f8ee7411df910480ad6b2d60db83"
    "youtube    com.google.android.youtube   3d7a1223019aa39d9ea0e3436ab7c0896bfb4fb679f4de5fe7c23f326c8f994a"
    "vlc        org.videolan.vlc             c8768d2cea0c4b622e419b4b4715981946821e4ebc035fb41776cad395a7f68e"
    "firefox    org.mozilla.firefox          a78b62a5165b4494b2fead9e76a280d22d937fee6251aece599446b2ea319b04"
)

serial="${TAB_SERIAL:-}"
if [[ -z "$serial" ]]; then
    tabs=()
    while read -r s; do
        # </dev/null: adb hands its standard input to the device, which would read the rest of
        # the device list that this loop reads (the tablet's line, when the phone comes first).
        [[ "$("$ADB" -s "$s" shell getprop ro.product.device 2>/dev/null </dev/null | tr -d '\r')" == J606L ]] && tabs+=("$s")
    done < <("$ADB" devices 2>/dev/null | awk 'NR > 1 && $2 == "device" { print $1 }')
    (( ${#tabs[@]} == 1 )) || die "${#tabs[@]} J606L devices on adb; connect one, or set TAB_SERIAL"
    serial="${tabs[0]}"
else
    [[ "$("$ADB" -s "$serial" shell getprop ro.product.device 2>/dev/null | tr -d '\r')" == J606L ]] \
        || die "TAB_SERIAL is not a J606L on adb"
fi
mask() { sed "s/$serial/SERIAL/g"; }

bad=0
line() { printf '%-11s %s\n' "$1" "$2" | mask; }
refuse() { line "$1" "REFUSED: $2"; bad=$((bad + 1)); }

for e in "${APPS[@]}"; do
    read -r app pkg pin <<<"$e"
    dir="$TAB_APPS/$app"
    apk="$(find "$dir" -maxdepth 1 -name '*.apk' 2>/dev/null | sort -V | tail -n 1)"
    [[ -n "$apk" ]] || { refuse "$app" "no APK file in $dir"; continue; }
    name="${apk##*/}"

    sum="$(awk -v f="$name" '{ n = $2; sub(/^\*/, "", n) } n == f { print $1; exit }' "$dir/SHA256SUMS" 2>/dev/null)"
    [[ -n "$sum" ]] || { refuse "$app" "$name is not in $dir/SHA256SUMS"; continue; }
    [[ "$(sha256sum "$apk" | cut -d' ' -f1)" == "$sum" ]] || { refuse "$app" "$name does not match its checksum"; continue; }

    if ! certs="$(apk_signers "$apk" 2>/dev/null)"; then
        refuse "$app" "$name does not verify (apksig)"; continue
    fi
    grep -q -x -E "v[0-9.]+ $pin" <<<"$certs" \
        || { refuse "$app" "$name is not signed with the pinned certificate ${pin:0:16}…"; continue; }

    badging="$("$AAPT2" dump badging "$apk" 2>/dev/null | head -n 1)"
    fpkg="$(sed -n "s/^package: name='\([^']*\)'.*/\1/p" <<<"$badging")"
    fvc="$(sed -n "s/.* versionCode='\([0-9]*\)'.*/\1/p" <<<"$badging")"
    [[ "$fpkg" == "$pkg" ]] || { refuse "$app" "$name is package '${fpkg:-?}', not $pkg"; continue; }
    [[ -n "$fvc" ]] || { refuse "$app" "$name has no versionCode"; continue; }

    # pm matches substrings (com.google.android.youtube.tv): take the exact package only.
    ivc="$("$ADB" -s "$serial" shell pm list packages --show-versioncode "$pkg" 2>/dev/null | tr -d '\r' \
           | awk -v p="package:$pkg" '$1 == p { sub(/^versionCode:/, "", $2); print $2; exit }')"
    if [[ -n "$ivc" ]] && (( ivc >= fvc )); then
        line "$app" "up to date (installed $ivc >= file $fvc)"; continue
    fi
    if (( dry )); then
        line "$app" "would install $name ($fvc; installed: ${ivc:-none})"; continue
    fi
    out="$("$ADB" -s "$serial" install -r "$apk" 2>&1)"
    if [[ $? == 0 && "$out" == *Success* ]]; then
        line "$app" "installed $name ($fvc; before: ${ivc:-none})"
    else
        line "$app" "FAILED: $(tail -n 1 <<<"$out")"; bad=$((bad + 1))
    fi
done
exit "$bad"
