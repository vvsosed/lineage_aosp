#!/usr/bin/env bash
# tab-flash.sh on an image folder without system/build.prop must say why it stops (under
# set -euo pipefail the failing awk ended it silently with exit code 2). Writes nothing: the
# script stops before it looks for the tablet.
set -uo pipefail
d="$(mktemp -d)"; trap 'rm -rf "$d"' EXIT
for i in boot dtbo vbmeta vbmeta_system recovery system system_ext product vendor; do : > "$d/$i.img"; done
mkdir -p "$d/vendor"; echo 'ro.product.vendor.device=J606L' > "$d/vendor/build.prop"
repo="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
out="$(ADB=false FASTBOOT=false "$repo/scripts/tab-flash.sh" "$d" 2>&1)"; rc=$?
echo "exit=$rc output: ${out:-<none>}"
[[ $rc -ne 0 && "$out" == *system/build.prop* ]] && { echo "ok    tab-flash.sh names the missing system/build.prop"; exit 0; }
echo "FAIL  tab-flash.sh stopped without saying why"; exit 1
