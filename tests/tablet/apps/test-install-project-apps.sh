#!/usr/bin/env bash
# Task 1: install_project_apps (scripts/env.sh) unpacks microG's native libraries for x86_64
# (the notebook's car images) and arm64 (the tablet), and again only when microG's file changes.
# Runs on the host against stand-in APKs (zips) in temporary directories.
set -u
project="${1:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)}"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
fails=0; fail() { echo "FAIL $*"; fails=$((fails+1)); }
mkapk() {   # $1 = output file; stand-in APK with lib/x86_64/a.so, lib/arm64-v8a/{b,c}.so
    local d; d="$(mktemp -d -p "$w")"
    mkdir -p "$d/lib/x86_64" "$d/lib/arm64-v8a" "$d/lib/x86"
    echo a > "$d/lib/x86_64/a.so"; echo b > "$d/lib/arm64-v8a/b.so"; echo c > "$d/lib/arm64-v8a/c.so"
    echo x > "$d/lib/x86/x.so"; echo m > "$d/AndroidManifest.xml"
    python3 -I -c 'import os, sys, zipfile
z = zipfile.ZipFile(sys.argv[1], "w")
for r, _, fs in os.walk(sys.argv[2]):
    for f in fs: z.write(os.path.join(r, f), os.path.relpath(os.path.join(r, f), sys.argv[2]))
z.close()' "$1" "$d"
}
mkdir -p "$w/work/apps/microg" "$w/work/apps/googlemaps" "$w/src"
mkapk "$w/work/apps/microg/com.google.android.gms-100.apk"
mkapk "$w/work/apps/microg/com.android.vending-100.apk"
mkapk "$w/work/apps/googlemaps/com.google.android.apps.maps_1.apk"
run() { ( export AOSP_SRC="$w/src" AOSP_WORK="$w/work"; source "$project/scripts/env.sh"; install_project_apps ) 2>&1; }
lib="$w/src/device/shared/apps/google/microg-lib"

out="$(run)"; echo "$out" | sed 's/^/  run 1: /'
[[ -f "$lib/x86_64/a.so" ]] || fail "run 1: no x86_64/a.so"
[[ "$(ls "$lib/arm64" 2>/dev/null | tr '\n' ' ')" == "b.so c.so " ]] || fail "run 1: arm64 holds '$(ls "$lib/arm64" 2>/dev/null | tr '\n' ' ')', want 'b.so c.so '"
[[ ! -e "$lib/x86" && ! -e "$lib/arm64-v8a" ]] || fail "run 1: an unexpected library folder"

out="$(run)"; echo "$out" | sed 's/^/  run 2: /'
grep -q unpacked <<<"$out" && fail "run 2: unpacked again although nothing changed"

rm -f "$lib/arm64/b.so"
mkapk "$w/work/apps/microg/com.google.android.gms-200.apk"
out="$(run)"; echo "$out" | sed 's/^/  run 3: /'
grep -q unpacked <<<"$out" || fail "run 3: a newer microG file was not unpacked"
[[ -f "$lib/arm64/b.so" && -f "$lib/x86_64/a.so" ]] || fail "run 3: libraries missing after the new file"

echo "failures: $fails"; exit "$fails"
