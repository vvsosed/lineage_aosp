#!/usr/bin/env bash
# Task 7: libsdmcore.so must carry patch 0003 (no zero bandwidth votes sent to the driver). Reads only.
P="${1:-$HOME/aosp/out/target/product/J606L}"
fail=0
for l in vendor/lib64/libsdmcore.so vendor/lib/libsdmcore.so; do
  [[ -e "$P/$l" ]] || continue
  strings "$P/$l" | grep -q -F 'No bandwidth votes: the driver votes its maximum bandwidth and clock' || { echo "FAIL: $l lacks patch 0003"; fail=$((fail+1)); }
done
echo "failures: $fail"; exit $(( fail > 0 ))
