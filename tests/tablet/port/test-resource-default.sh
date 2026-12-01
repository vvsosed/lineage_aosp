#!/usr/bin/env bash
# Task 7: libsdmcore.so must carry patch 0002 (the default resource manager never hands out a
# virtual pipe alone, and reserves no DMA pipes as "splash RGB pipes"). Reads only.
P="${1:-$HOME/aosp/out/target/product/J606L}"
fail=0
for l in vendor/lib64/libsdmcore.so vendor/lib/libsdmcore.so; do
  [[ -e "$P/$l" ]] || continue
  strings "$P/$l" | grep -q -F 'Virtual pipe %d (master %d) is not used on its own' || { echo "FAIL: $l lacks patch 0002"; fail=$((fail+1)); }
done
echo "failures: $fail"; exit $(( fail > 0 ))
