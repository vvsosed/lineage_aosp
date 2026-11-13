#!/usr/bin/env bash
# Stage 2: build Android with the AOSP product and produce a bootable disk image.
# Runs inside the build container:
#   scripts/container.sh scripts/build-aosp.sh [make targets...]
# Default target: diskimage-vda  ->  $OUT_DIR/target/product/virtio_x86_64/disk-vda.img
#
# PRODUCT_PREFIX=lineage builds the LineageOS product instead (the fallback); that
# product builds its kernel inline, so the kernel source is put back first.
set -eo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
require_container
cd "$AOSP_SRC"

prefix="${PRODUCT_PREFIX:-aosp}"
targets=("$@")
[[ ${#targets[@]} -gt 0 ]] || targets=(diskimage-vda)

if [[ "$prefix" == "aosp" ]]; then
    ls device/virt/kernel-virtio/*/*/kernel device/virt/kernel-virtio/*/*/*/kernel >/dev/null 2>&1 \
        || die "no prebuilt kernel under device/virt/kernel-virtio; run scripts/build-kernel.sh first"

    # With the kernel source present the device tree picks "source built kernel",
    # which an aosp_* product cannot do. Park it next to the tree.
    if [[ -e kernel/virt/virtio ]]; then
        [[ ! -e "$KERNEL_STASH" ]] || die "both kernel/virt/virtio and $KERNEL_STASH exist; remove one"
        echo "=== parking kernel source at $KERNEL_STASH ==="
        mv kernel/virt/virtio "$KERNEL_STASH"
    fi
else
    if [[ -d "$KERNEL_STASH" && ! -e kernel/virt/virtio ]]; then
        echo "=== restoring kernel source from $KERNEL_STASH ==="
        mv "$KERNEL_STASH" kernel/virt/virtio
    fi
fi

source build/envsetup.sh
source vendor/lineage/vars/aosp_target_release   # sets aosp_target_release

if [[ "$prefix" == "aosp" ]]; then
    # Select the product through the environment instead of `lunch`: LineageOS's
    # lunch runs roomservice, which would download the kernel source again.
    export TARGET_PRODUCT="aosp_$AOSP_DEVICE"
    export TARGET_RELEASE="$aosp_target_release"
    export TARGET_BUILD_VARIANT="$AOSP_VARIANT"
    export LINEAGE_BUILD=
else
    breakfast "$AOSP_DEVICE" "$AOSP_VARIANT"
fi

echo "=== building ${targets[*]} for ${TARGET_PRODUCT}-${TARGET_RELEASE}-${TARGET_BUILD_VARIANT}: $(date -Is) ==="
m ${BUILD_JOBS:+-j"$BUILD_JOBS"} "${targets[@]}"
echo "=== build finished: $(date -Is) ==="
ls -l "$PRODUCT_OUT_DIR"/disk-vda.img 2>/dev/null || true
