#!/usr/bin/env bash
# Fetches the files of Google's text-to-speech engine from a running car image (the VM, where a
# store installed or updated it) into ~/aosp/apps/googletts, from where the builds take them
# (install_project_speech in env.sh). Host side; changes nothing on the device.
#
#   scripts/speech-files.sh ADDRESS     "localhost" for the VM
#   scripts/speech-files.sh --check     only checks the files that are there
#
# Google Play delivers the app in four files that belong together. They are taken only as a
# complete set: the four that device/shared/apps/googletts/Android.bp installs, all of one
# version, all signed by Google. Until that is known the files in place are not touched; a
# version that is replaced is kept beside them (googletts-<version code>).
set -uo pipefail
exec < /dev/null   # adb passes its standard input to the device

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$here/env.sh"
ADB="${ADB:-adb}"
# ADB, AAPT2 and APK_SIGNERS are replaced in the tests, as in tab-apps.sh.
jar="$AOSP_OUT/host/linux-x86/framework/apksigner.jar"
apk_signers() {
    if [[ -n "${APK_SIGNERS:-}" ]]; then "$APK_SIGNERS" "$1"
    else java -cp "$jar" "$here/apk-signers.java" "$1"; fi
}
AAPT2="${AAPT2:-$AOSP_SRC/prebuilts/sdk/tools/linux/bin/aapt2}"
die() { echo "ERROR: $*" >&2; exit 1; }

pkg=com.google.android.tts
# Google's certificate, the original signer of its lineage (tab-apps.sh pins it for Google Maps)
pin=f0fd6c5b410f25cb25c3b53346c8972fae30f8ee7411df910480ad6b2d60db83
want=(base.apk split_config.en.apk split_config.hdpi.apk split_config.x86_64.apk)
dir="$AOSP_WORK/apps/googletts"

name= version=
examine() {   # $1 = file: sets name (what the build calls this part) and version, or ends the script
    local badging p split
    badging="$("$AAPT2" dump badging "$1" 2>/dev/null | head -n 1)"
    p="$(sed -n "s/^package: name='\([^']*\)'.*/\1/p" <<<"$badging")"
    version="$(sed -n "s/.* versionCode='\([0-9]*\)'.*/\1/p" <<<"$badging")"
    split="$(sed -n "s/.* split='\([^']*\)'.*/\1/p" <<<"$badging")"
    [[ "$p" == "$pkg" && -n "$version" ]] || die "${1##*/} is package '${p:-?}', not $pkg"
    apk_signers "$1" 2>/dev/null | grep -q -x -E "v[0-9.]+ $pin" || die "${1##*/} is not signed by Google"
    name="${split:+split_$split}"; name="${name:-base}.apk"
}

check_set() {   # $1 = folder: exactly the wanted files, each the part its name says, one version
    local f first=
    [[ "$(cd "$1" && find . -maxdepth 1 -name '*.apk' -printf '%f\n' | LC_ALL=C sort | tr '\n' ' ')" == "${want[*]} " ]] \
        || die "the build needs ${want[*]}; here are: $(cd "$1" && echo *.apk)"
    for f in "${want[@]}"; do
        examine "$1/$f"
        [[ "$name" == "$f" ]] || die "$f is really $name"
        first="${first:-$version}"
        [[ "$version" == "$first" ]] || die "files of two versions: $f is $version, ${want[0]} is $first"
    done
}

# A missing tool must not read as a wrong file.
[[ -x "$AAPT2" ]] || die "no $AAPT2 (the source tree)"
[[ -n "${APK_SIGNERS:-}" ]] || { [[ -f "$jar" ]] && command -v java > /dev/null; } \
    || die "cannot check signatures: needs java and $jar (a build output)"

case "${1:-}" in
    --check)
        [[ -d "$dir" ]] || die "no $dir"
        check_set "$dir"
        (cd "$dir" && sha256sum --check --quiet SHA256SUMS) || die "SHA256SUMS does not match"
        echo "complete, version $version, signed by Google"; exit 0 ;;
    ""|-*) die "usage: $0 ADDRESS | --check" ;;
esac
addr="$1"; [[ "$addr" == *:* ]] || addr="$addr:5555"

mkdir -p "$AOSP_WORK/apps"
new="$(mktemp -d -p "$AOSP_WORK/apps" .googletts.XXXXXX)" || die "cannot write to $AOSP_WORK/apps"
trap 'rm -rf "$new"' EXIT
mkdir "$new/raw" "$new/set"
# user 10 is the person at the screen of a car image
mapfile -t paths < <("$ADB" -s "$addr" shell pm path --user 10 "$pkg" 2>/dev/null | tr -d '\r' | sed -n 's/^package://p')
(( ${#paths[@]} )) || die "the device has no $pkg (or does not answer)"
for p in "${paths[@]}"; do
    "$ADB" -s "$addr" pull "$p" "$new/raw/${p##*/}" > "$new/adb" 2>&1 || die "copying ${p##*/} failed: $(tail -n 1 "$new/adb")"
    examine "$new/raw/${p##*/}"
    [[ ! -e "$new/set/$name" ]] || die "two files are $name"
    mv "$new/raw/${p##*/}" "$new/set/$name"
done
check_set "$new/set"
(cd "$new/set" && sha256sum "${want[@]}" > SHA256SUMS) || die "sha256sum failed"
chmod 755 "$new/set"; chmod 644 "$new/set/"*

if cmp -s "$new/set/SHA256SUMS" "$dir/SHA256SUMS" && (cd "$dir" && sha256sum --check --status SHA256SUMS); then
    echo "version $version is already in $dir"; exit 0
fi
if [[ -e "$dir" ]]; then
    old="$("$AAPT2" dump badging "$dir/base.apk" 2>/dev/null | sed -n "1s/.* versionCode='\([0-9]*\)'.*/\1/p")"
    keep="$dir-${old:-unknown}"; [[ ! -e "$keep" ]] || keep="$keep.$(date +%Y%m%d%H%M%S)"
    mv "$dir" "$keep" || die "cannot move $dir aside"
    echo "the files before it are in $keep"
fi
mv "$new/set" "$dir" || die "cannot put the files into $dir"
echo "version $version is in $dir: the next car build takes it"
