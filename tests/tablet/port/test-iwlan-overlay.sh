#!/usr/bin/env bash
# Task 8: no overlay of the image names a WLAN data, network or qualified-networks service
# (Android 17 has no legacy IWLAN mode; Qualcomm's vendor.qti.iwlan never answers network
# registration requests without its HAL, and the service state poll then never completes). Reads only.
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
P="${1:-$AOSP_OUT/target/product/J606L}"
A=$AOSP_OUT/host/linux-x86/bin/aapt2
fail=0
while IFS= read -r f; do
  v=$("$A" dump resources "$f" 2>/dev/null | grep -A1 -E 'string/config_(wlan_data_service_package|wlan_network_service_package|qualified_networks_service_package)$' | grep -E '^\s+\(' | grep -v '""')
  [[ -n "$v" ]] && { echo "FAIL: ${f#$P/} names a service: $(echo $v | tr '\n' ' ')"; fail=$((fail+1)); }
done < <(find "$P"/{product,vendor,system_ext,odm}/overlay -name '*.apk' 2>/dev/null)
echo "failures: $fail"; exit $(( fail > 0 ))
