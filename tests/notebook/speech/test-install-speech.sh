#!/usr/bin/env bash
# install_project_speech (scripts/env.sh) puts the text-to-speech engine's modules and its four
# files into the source tree: only when all are there and match SHA256SUMS; and aosp_car.mk
# takes the engine only then. Runs on the host against stand-in files in temporary directories.
set -u
project="${1:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)}"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
fails=0; fail() { echo "FAIL $*"; fails=$((fails+1)); }
files=(base.apk split_config.en.apk split_config.hdpi.apk split_config.x86_64.apk)
apps="$w/work/apps/googletts"; tree="$w/src/device/shared/apps/googletts"
mkdir -p "$w/src" "$apps"
run() { ( export AOSP_SRC="$w/src" AOSP_WORK="$w/work"; source "$project/scripts/env.sh"; set -e; "${1:-install_project_speech}" ) 2>&1; }
sums() { ( cd "$apps" && sha256sum ./*.apk > SHA256SUMS ); }

out="$(run)" || fail "no files: the build would stop: $out"
[[ ! -e "$tree" ]] || fail "no files: the modules are in the tree all the same"

for f in "${files[@]}"; do echo "$f one" > "$apps/$f"; done; sums
out="$(run)" || fail "all files: $out"
[[ -f "$tree/Android.bp" ]] || fail "all files: no Android.bp in the tree"
for f in "${files[@]}"; do cmp -s "$apps/$f" "$tree/$f" || fail "all files: $f is not in the tree"; done
# every file that Android.bp names is one that the function installs, and the other way round
named="$(sed -n 's/^ *apk: "\(.*\)",$/\1/p' "$project/device/shared/apps/googletts/Android.bp" | sort | tr '\n' ' ')"
[[ "$named" == "$(printf '%s\n' "${files[@]}" | sort | tr '\n' ' ')" ]] || fail "Android.bp names: $named"

echo "base two" > "$apps/base.apk"
out="$(run)" && fail "a file that does not match SHA256SUMS was taken"
grep -q 'ERROR.*googletts' <<<"$out" || fail "wrong checksum: no explanation: $out"
sums; run > /dev/null; cmp -s "$apps/base.apk" "$tree/base.apk" || fail "the new version did not arrive"

# a file that the list does not name is unchecked: not taken, whatever it holds
for f in "${files[@]}"; do
    sed -i "/$f/d" "$apps/SHA256SUMS"
    out="$(run)" && fail "$f is not in SHA256SUMS and was taken"
    grep -q "ERROR.*$f" <<<"$out" || fail "$f not in SHA256SUMS: not named: $out"
    sums
done

rm "$apps/split_config.hdpi.apk"
out="$(run)" || fail "one file missing: the build would stop: $out"
[[ ! -e "$tree" ]] || fail "one file missing: the modules stay in the tree"
grep -q 'split_config.hdpi.apk' <<<"$out" || fail "one file missing: not named: $out"

# install_project_apps, which the builds call, brings the engine also when microG is missing
echo x > "$apps/split_config.hdpi.apk"; sums; run install_project_apps > /dev/null
[[ -f "$tree/Android.bp" ]] || fail "install_project_apps did not install the engine"

# the product makefile, read by make in a stand-in tree
mk="$project/device/shared/products/aosp_car.mk"
packages() { ( cd "$1" && printf 'inherit-product =\nTARGET_COPY_OUT_PRODUCT := product\ninclude %s\nall: ; @echo $(PRODUCT_PACKAGES)\n' "$mk" | make -s -f - 2>&1 ); }
grep -qw GoogleTtsPrebuilt <<<"$(packages "$w/src")" || fail "aosp_car.mk leaves the engine out"
mkdir "$w/empty"; grep -q GoogleTts <<<"$(packages "$w/empty")" && fail "aosp_car.mk names the engine without its files"

echo "failures: $fails"; exit "$fails"
