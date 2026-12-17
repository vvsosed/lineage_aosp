#!/usr/bin/env bash
# Task 5: the notebook's build output (tm1709_car) against Task 1's baseline.
#   test-notebook-unchanged.sh [BASELINE] [PRODUCT_OUT]
# Same file names; every file byte-identical, except build.prop files whose only difference
# is the build time: with this build's ro.build.date, ro.build.date.utc (also the value of
# ro.*.build.version.incremental) put back to the baseline build's, a build.prop must give
# the baseline's checksum. Reads only.
set -u
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
B="${1:-$AOSP_WORK/logs/tablet-port-2026-11-29/notebook-baseline.sha256}"
P="${2:-$AOSP_OUT/target/product/tm1709_car}"
old_date='Fri Nov 20 20:22:20 UTC 2026'   # the baseline build (notebook, 20:36 UTC 2026-11-20)
old_utc=1795206140
fails=0
fail() { echo "FAIL $*"; fails=$((fails+1)); }
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT

cd "$P" || { echo "no $P"; exit 1; }
find system system_ext product vendor odm vendor_dlkm system_dlkm -type f -print0 | sort -z | tr '\0' '\n' > "$t/now"
sed -E 's/^[0-9a-f]{64}  //' "$B" > "$t/base"
diff "$t/base" "$t/now" > "$t/names" || fail "file names differ from the baseline: $(grep -c '^[<>]' "$t/names") line(s)"

new_date="$(sed -n 's/^ro\.build\.date=//p' system/build.prop)"
new_utc="$(sed -n 's/^ro\.build\.date\.utc=//p' system/build.prop)"
[[ -n "$new_date" && "$new_utc" =~ ^[0-9]+$ ]] || fail "no build time in system/build.prop"
identical=0; timed=0
while IFS= read -r line; do
    want="${line:0:64}"; rel="${line:66}"
    [[ -f "$rel" ]] || continue                   # missing: counted by the name check
    got="$(sha256sum < "$rel" | cut -c1-64)"
    if [[ "$got" == "$want" ]]; then identical=$((identical+1)); continue; fi
    if [[ "$rel" == */build.prop || "$rel" == build.prop ]]; then
        got="$(sed -E -e "s/=${new_date}\$/=${old_date}/" \
                      -e "s/^(ro\.([a-z_]+\.)?build\.(date\.utc|version\.incremental))=${new_utc}\$/\1=${old_utc}/" \
                      "$rel" | sha256sum | cut -c1-64)"
        if [[ "$got" == "$want" ]]; then timed=$((timed+1)); continue; fi
        fail "$rel differs from the baseline beyond the build time"
    else
        fail "$rel differs from the baseline"
    fi
done < "$B"
echo "identical: $identical; differing only by the build time: $timed; baseline lines: $(wc -l < "$B")"
echo "failures: $fails"
exit "$fails"
