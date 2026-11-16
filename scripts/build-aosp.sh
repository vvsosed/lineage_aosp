#!/usr/bin/env bash
# Stage 2: build Android with the AOSP product and produce a bootable disk image.
# Runs inside the build container:
#   scripts/container.sh scripts/build-aosp.sh [make targets...]
# Default target: diskimage-vda  ->  out/target/product/virtio_x86_64/disk-vda.img
# (on the host: $AOSP_OUT/target/product/virtio_x86_64/disk-vda.img)
#
# PRODUCT_PREFIX=lineage builds the LineageOS product instead (the fallback); that
# product builds its kernel inline, so the kernel source's Makefile is restored first.
set -eo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
require_container
cd "$AOSP_SRC"

prefix="${PRODUCT_PREFIX:-aosp}"
targets=("$@")
[[ ${#targets[@]} -gt 0 ]] || targets=(diskimage-vda)

install_project_device
install_project_apps
apply_project_patches

if [[ "$prefix" == "aosp" ]]; then
    # Quick check before anything is changed; the exact directory is checked below.
    [[ -n "$(find device/virt/kernel-virtio -maxdepth 4 -type f -name kernel -print -quit 2>/dev/null)" ]] \
        || die "no prebuilt kernel under device/virt/kernel-virtio; run scripts/build-kernel.sh first"

    # With the kernel source usable the device tree picks "source built kernel",
    # which an aosp_* product cannot do. Hide its Makefile (see env.sh).
    kernel_source_hide
else
    kernel_source_show
fi

source build/envsetup.sh
source vendor/lineage/vars/aosp_target_release   # sets aosp_target_release

if [[ "$prefix" == "aosp" ]]; then
    # Select the product through the environment instead of `lunch`: LineageOS's
    # lunch runs roomservice, which needs the network and may sync projects again.
    export TARGET_PRODUCT="$AOSP_PRODUCT"
    export TARGET_RELEASE="$aosp_target_release"
    export TARGET_BUILD_VARIANT="$AOSP_VARIANT"
    export LINEAGE_BUILD=

    prebuilt_dir="$(get_build_var TARGET_PREBUILT_KERNEL_DIR)"
    [[ -f "$prebuilt_dir/kernel" ]] \
        || die "no prebuilt kernel for $AOSP_DEVICE at '$prebuilt_dir'; run scripts/build-kernel.sh for this device first"
    echo "=== prebuilt kernel: $prebuilt_dir ($(cat "$prebuilt_dir/.kernel_version.txt" 2>/dev/null || echo unknown version)) ==="
else
    breakfast "$AOSP_DEVICE" "$AOSP_VARIANT"
fi

echo "=== building ${targets[*]} for ${TARGET_PRODUCT}-${TARGET_RELEASE}-${TARGET_BUILD_VARIANT}: $(date -Is) ==="
m ${BUILD_JOBS:+-j"$BUILD_JOBS"} "${targets[@]}"
echo "=== build finished: $(date -Is) ==="
ls -l "$PRODUCT_OUT_DIR"/disk-vda.img 2>/dev/null || true
