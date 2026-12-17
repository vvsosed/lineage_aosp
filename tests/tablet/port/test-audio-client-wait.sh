#!/usr/bin/env bash
# The framework waits up to 20 s for audioserver (audio.service.client_wait_ms, read once per
# process by libaudioclient). With the stock 5 s, a boot whose audioserver comes up late leaves
# AudioService with an empty list of product strategies for good: every volume group is -1, no
# volume range reaches the policy manager, and every track plays at volume "nan" (silence).
# Checks the build output: exactly one value, in the product's build.prop, 20000.
set -u
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
O="${1:-$AOSP_OUT/target/product/J606L}"
fails=0
hits="$(grep -H '^audio\.service\.client_wait_ms=' "$O"/{system,system_ext,product,vendor,odm}/etc/build.prop "$O"/system/build.prop 2>/dev/null)"
echo "${hits:-no line}"
[[ "$(grep -c . <<<"$hits")" == 1 ]] || { echo "FAIL want exactly one line"; fails=$((fails+1)); }
grep -q "/product/etc/build.prop:audio.service.client_wait_ms=20000$" <<<"$hits" \
    || { echo "FAIL want audio.service.client_wait_ms=20000 in product/etc/build.prop"; fails=$((fails+1)); }
echo "failures: $fails"; exit "$fails"
