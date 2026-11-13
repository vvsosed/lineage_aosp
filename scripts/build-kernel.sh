#!/usr/bin/env bash
# Stage 1: build the kernel with the LineageOS product and publish it as the
# prebuilt kernel that the AOSP product needs. Runs inside the build container:
#   scripts/container.sh scripts/build-kernel.sh
#
# Why: only lineage_* products can build the kernel inline. aosp_* products take a
# prebuilt from device/virt/kernel-virtio/, which `m prebuilt-kernel-repo` produces.
set -eo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
require_container
cd "$AOSP_SRC"

# The kernel source must be in the tree for this stage.
if [[ -d "$KERNEL_STASH" && ! -e kernel/virt/virtio ]]; then
    echo "=== restoring kernel source from $KERNEL_STASH ==="
    mkdir -p kernel/virt
    mv "$KERNEL_STASH" kernel/virt/virtio
fi

source build/envsetup.sh
# Fetches the device trees and their dependencies on first run (roomservice).
breakfast "$AOSP_DEVICE"

[[ -f kernel/virt/virtio/Makefile ]] || die "kernel source missing at kernel/virt/virtio"

m ${BUILD_JOBS:+-j"$BUILD_JOBS"} prebuilt-kernel-repo

prebuilt_dir="$(get_build_var TARGET_PREBUILT_KERNEL_DIR)"
built="$PRODUCT_OUT_DIR/kernel-virtio"
[[ -d "$built" ]] || die "expected build result at $built"

echo "=== publishing $built -> device/virt/kernel-virtio (build expects $prebuilt_dir) ==="
mkdir -p device/virt/kernel-virtio
rsync -a --delete "$built"/ device/virt/kernel-virtio/

[[ -f "$prebuilt_dir/kernel" ]] || die "no kernel at $prebuilt_dir/kernel after copy; layout mismatch"
echo "kernel:  $(ls -l "$prebuilt_dir/kernel")"
echo "modules: $(find "$prebuilt_dir" -maxdepth 1 -name '*.ko' | wc -l)"
echo "version: $(cat "$prebuilt_dir/.kernel_version.txt" 2>/dev/null || echo unknown)"
echo "=== kernel stage finished: $(date -Is) ==="
