#!/usr/bin/env bash
# Task 7: the built display HAL core (vendor/lib64/libsdmcore.so) carries the change of
# patches/hardware/qcom-caf/sm8250/display/0001 (its new log message) and not the old one.
# Reads only.
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
P="${1:-$AOSP_OUT/target/product/J606L}"
f="$P/vendor/lib64/libsdmcore.so"
fails=0
s="$(strings "$f")"
grep -q 'Panel features unavailable (error %d); the display is created without them' <<<"$s" \
    || { echo "FAIL $f lacks the patch's message"; fails=$((fails+1)); }
grep -q 'Failed to setup panel feature factory' <<<"$s" \
    && { echo "FAIL $f still has the old message"; fails=$((fails+1)); }
echo "failures: $fails"; exit "$fails"
