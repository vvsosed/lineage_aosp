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
# Only the VM and the notebook have this stage: every other device is a LineageOS product
# whose kernel build-aosp.sh builds inline (the same rule as there).
[[ "$AOSP_DEVICE" == virtio_x86_64* || "$AOSP_DEVICE" == tm1709* ]] \
    || die "$AOSP_DEVICE has no kernel stage: build-aosp.sh builds its kernel inline"
# The Automotive devices use the kernel of the device they are built on.
[[ "$AOSP_DEVICE" != *_car ]] \
    || die "$AOSP_DEVICE has no kernel of its own; run this stage with AOSP_DEVICE=${AOSP_DEVICE%_car}"
cd "$AOSP_SRC"

# The kernel source must be usable for this stage (build-aosp.sh hides its Makefile).
kernel_source_show

install_project_device

source build/envsetup.sh
# Fetches the device trees and their dependencies on first run (roomservice).
breakfast "$AOSP_DEVICE"

[[ -f kernel/virt/virtio/Makefile ]] || die "kernel source missing at kernel/virt/virtio"

# After breakfast, which on a new PC downloads the kernel source. build-aosp.sh applies the
# patches too, but it takes the kernel ready-made: one to the kernel has to be in here.
apply_project_patches

m ${BUILD_JOBS:+-j"$BUILD_JOBS"} prebuilt-kernel-repo

# The result is at kernel-virtio/<kernel version>/<arch>/[<page size>/] in the product
# output. Each device has its own prebuilt directory (TARGET_PREBUILT_KERNEL_USE), so
# publishing one device's kernel leaves the others alone.
prebuilt_dir="$(get_build_var TARGET_PREBUILT_KERNEL_DIR)"
[[ "$prebuilt_dir" == device/virt/kernel-virtio/* ]] || die "unexpected TARGET_PREBUILT_KERNEL_DIR: '$prebuilt_dir'"
mapfile -t built_kernels < <(find "$PRODUCT_OUT_DIR/kernel-virtio" -type f -name kernel 2>/dev/null)
[[ ${#built_kernels[@]} -eq 1 ]] || die "expected exactly one kernel under $PRODUCT_OUT_DIR/kernel-virtio, found ${#built_kernels[@]}"
built="$(dirname "${built_kernels[0]}")"

echo "=== publishing $built -> $prebuilt_dir ==="
mkdir -p "$prebuilt_dir"
rsync -a --delete "$built"/ "$prebuilt_dir"/

[[ -f "$prebuilt_dir/kernel" ]] || die "no kernel at $prebuilt_dir/kernel after copy; layout mismatch"
echo "kernel:  $(ls -l "$prebuilt_dir/kernel")"
echo "modules: $(find "$prebuilt_dir" -maxdepth 1 -name '*.ko' | wc -l)"
echo "version: $(cat "$prebuilt_dir/.kernel_version.txt" 2>/dev/null || echo unknown)"
echo "=== kernel stage finished: $(date -Is) ==="
