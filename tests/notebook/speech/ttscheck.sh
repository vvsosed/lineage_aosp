#!/usr/bin/env bash
# Does the text-to-speech of a running car image work for an app? Builds the test app
# (TtsProbe.java; needs the source tree and a build output), installs it for the person at the
# screen (user 10), runs it and removes it. Nothing is heard: the sentences go into files, which
# are checked for sound and kept in OUTDIR. Other settings of the device stay as they are.
#   tests/notebook/speech/ttscheck.sh ADDRESS OUTDIR [LANGUAGE...]    (default en-US de-DE)
# TTS_WAIT=SECONDS is the time for one sentence (60; the first one in a language downloads its
# voice). Exit code = languages without sound; 98 = the test itself failed.
set -uo pipefail
exec < /dev/null
usage="usage: ttscheck.sh ADDRESS OUTDIR [LANGUAGE...]"
addr="${1:?$usage}"; [[ "$addr" == *:* ]] || addr="$addr:5555"
out="${2:?$usage}"; shift 2
(( $# )) || set -- en-US de-DE
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$here/../../../scripts/env.sh"
require_source
sdk="$AOSP_SRC/prebuilts/sdk/current/public/android.jar"
host="$AOSP_OUT/host/linux-x86"
key="$AOSP_SRC/build/make/target/product/security/testkey"
pkg=local.test.ttsprobe
wait="${TTS_WAIT:-60}"
w="$(mktemp -d)"; installed=
die() { echo "ERROR: $*" >&2; exit 98; }
a() { timeout --foreground "${limit:-60}" adb -s "$addr" "$@"; }
# However the script ends, the test app goes, and with it the files that it made.
finish() {
    if [[ -n "$installed" ]]; then
        a uninstall --user 10 "$pkg" > /dev/null 2>&1 || echo "WARNING: the test app $pkg is still on the device" >&2
    fi
    rm -rf "$w"
}
trap finish EXIT; trap 'exit 98' INT TERM HUP

aapt2="$AOSP_SRC/prebuilts/sdk/tools/linux/bin/aapt2"; [[ -x "$aapt2" ]] || aapt2="$host/bin/aapt2"
mkdir -p "$w/cls" "$out"
javac --release 17 -nowarn -Xlint:none -cp "$sdk" -d "$w/cls" "$here/TtsProbe.java" 2> "$w/javac" || die "javac: $(cat "$w/javac")"
mapfile -t classes < <(find "$w/cls" -name '*.class')
"$host/bin/d8" --min-api 34 --lib "$sdk" --output "$w" "${classes[@]}" || die "d8"
"$aapt2" link -o "$w/probe.apk" --manifest "$here/AndroidManifest.xml" -I "$sdk" --min-sdk-version 34 --target-sdk-version 36 || die "aapt2"
python3 -I -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1], "a").write(sys.argv[2], "classes.dex")' "$w/probe.apk" "$w/classes.dex" || die "packing the test app"
java -jar "$host/framework/apksigner.jar" sign --key "$key.pk8" --cert "$key.x509.pem" "$w/probe.apk" 2> "$w/sign" || die "apksigner: $(cat "$w/sign")"

# What an interrupted run left behind would pass for this run's sound.
a uninstall --user 10 "$pkg" > /dev/null 2>&1
for l in "$@"; do rm -f "$out/$l.wav"; done
installed=1
a install -t --user 10 "$w/probe.apk" > "$w/install" 2>&1 || die "install: $(tail -1 "$w/install")"
langs="$(IFS=,; echo "$*")"
limit=$(( 60 + $# * (wait + 10) )) a shell am instrument --user 10 -w -e langs "$langs" -e wait "$wait" "$pkg/.TtsProbe" > "$w/raw" 2>&1; rc=$?
tr -d '\r' < "$w/raw" | sed -e '/^INSTRUMENTATION_/d' -e '/^$/d' | tee "$w/said"
if ! grep -q -x -e finished -e 'FAIL no speech engine' "$w/said"; then
    cat "$w/raw" >&2
    die "the test app did not come to its end (adb $rc; 124 = out of time)"
fi
files=()
for l in "$@"; do
    a exec-out su 0 cat "/data/user/10/$pkg/files/$l.wav" > "$out/$l.wav" 2>/dev/null
    files+=("$out/$l.wav")
done
python3 -I "$here/wavcheck.py" "${files[@]}"
