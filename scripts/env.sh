# Shared settings for all scripts. Source this file; do not execute it.
# Every value can be overridden from the environment.

# --- HDD: source tree -------------------------------------------------------
# The parent directory is what gets mounted into the container, so the kernel
# source can be parked next to the tree (outside it) for the AOSP-product build.
export AOSP_ROOT="${AOSP_ROOT:-/media/SosedData2/aosp}"
export AOSP_BRANCH="${AOSP_BRANCH:-lineage-24.0}"
export AOSP_SRC="${AOSP_SRC:-$AOSP_ROOT/$AOSP_BRANCH}"
export KERNEL_STASH="${KERNEL_STASH:-$AOSP_ROOT/kernel-virt-virtio.src}"

# --- NVMe: build output, ccache, container home, logs, VM disks ---------------
export AOSP_WORK="${AOSP_WORK:-$HOME/aosp}"
export OUT_DIR="${OUT_DIR:-$AOSP_WORK/out}"
export VM_DIR="${VM_DIR:-$AOSP_WORK/vm}"

# --- Build ------------------------------------------------------------------
export AOSP_IMAGE="${AOSP_IMAGE:-aosp-build:ubuntu24.04}"
export AOSP_DEVICE="${AOSP_DEVICE:-virtio_x86_64}"
export AOSP_VARIANT="${AOSP_VARIANT:-userdebug}"
export PRODUCT_OUT_DIR="$OUT_DIR/target/product/$AOSP_DEVICE"

die() { echo "ERROR: $*" >&2; exit 1; }

require_container() {
    [[ -n "${AOSP_IN_CONTAINER:-}" ]] || die "run this inside the build container: scripts/container.sh scripts/$(basename "$0")"
}
