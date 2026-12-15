#!/usr/bin/env bash
# Put the Lenovo Tab P11 LTE's proprietary files into the source tree (vendor/lenovo/J606L),
# from the stock package that scripts/tab-firmware.sh unpacked on the host. Runs inside the
# build container:
#   scripts/container.sh scripts/tab-extract.sh
#
# 1. device/arm64_tablet/J606L of this project is copied into the tree (the build copies it too,
#    once it is a product; the extraction needs it before that).
# 2. Its extract-files.py takes every file that proprietary-files.txt names from
#    $AOSP_TAB/S320435/dump, applies the fixups and writes the makefiles. It empties
#    vendor/lenovo/J606L first.
# 3. Its stock-dtb.py makes vendor/lenovo/J606L/prebuilt/ from the stock boot and dtbo
#    images: the device trees the kernel boots with (BoardConfig.mk points there).
# Nothing of it is in this repository: the files are Lenovo's.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$script_dir/env.sh"
require_container

fw="$AOSP_TAB/S320435"
[[ -f "$fw/images/SHA256SUMS" ]] \
    || die "no unpacked stock package in $fw; run scripts/tab-firmware.sh ZIP on the host first"
(cd "$fw/images" && sha256sum -c --quiet SHA256SUMS) || die "$fw/images does not match its SHA256SUMS"
[[ -d "$fw/dump" ]] || die "no dump directory in $fw"

dev=device/arm64_tablet/J606L
echo "=== installing $dev from the project into the source tree ==="
mkdir -p "$AOSP_SRC/$dev"
rsync -a --delete "$script_dir/../$dev"/ "$AOSP_SRC/$dev"/

cd "$AOSP_SRC/$dev"
echo "=== extract-files.py $fw/dump ==="
./extract-files.py "$fw/dump"

prebuilt="$AOSP_SRC/vendor/lenovo/J606L/prebuilt"
rm -rf -- "$prebuilt"
echo "=== stock-dtb.py ==="
python3 -I ./stock-dtb.py "$fw/images/boot.img" "$fw/images/dtbo.img" "$prebuilt"
echo "=== vendor/lenovo/J606L: $(find "$AOSP_SRC/vendor/lenovo/J606L" -type f | wc -l) files ==="
