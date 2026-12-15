#!/usr/bin/env bash
# The tablet's off-by-default build switches must reach the build inside the container
# (container.sh's -e list); unset they must arrive empty. Starts throwaway containers.
#   J606L_SELINUX_PERMISSIVE  device/arm64_tablet/J606L/BoardConfig.mk
#   J606L_WIDEVINE_L3         device/arm64_tablet/J606L/device.mk (final review, 2026-11-30)
cd "$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)" || exit 1
fail=0
for var in J606L_SELINUX_PERMISSIVE J606L_WIDEVINE_L3; do
    v=$(env "$var=true" scripts/container.sh bash -c "printf '[%s]' \"\${$var-unset}\"" < /dev/null 2>/dev/null | tail -1)
    [[ "$v" == "[true]" ]] || { echo "FAIL: $var=true, the container sees $v"; fail=$((fail+1)); }
    v=$(env -u "$var" scripts/container.sh bash -c "printf '[%s]' \"\${$var:-}\"" < /dev/null 2>/dev/null | tail -1)
    [[ "$v" == "[]" ]] || { echo "FAIL: $var unset, the container sees $v"; fail=$((fail+1)); }
done
echo "failures: $fail"; exit $(( fail > 0 ))
