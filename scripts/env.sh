# Shared settings for all scripts. Source this file; do not execute it.
# Every value can be overridden from the environment.

# --- HDD: source tree -------------------------------------------------------
# The parent directory is what gets mounted into the container.
export AOSP_ROOT="${AOSP_ROOT:-/media/SosedData2/aosp}"
export AOSP_BRANCH="${AOSP_BRANCH:-lineage-24.0}"
export AOSP_SRC="${AOSP_SRC:-$AOSP_ROOT/$AOSP_BRANCH}"
# Where earlier versions of these scripts parked the kernel source. Only used to move it
# back into the tree if it is still there (kernel_source_restore_dir below).
export KERNEL_STASH="${KERNEL_STASH:-$AOSP_ROOT/kernel-virt-virtio.src}"

# --- NVMe: build output, ccache, container home, logs, VM disks ---------------
export AOSP_WORK="${AOSP_WORK:-$HOME/aosp}"
# Build output directory on the host. container.sh also mounts it at $AOSP_SRC/out, and the
# build uses that default, relative "out": Android 17's build executor (siso) cannot load its
# configuration when OUT_DIR is an absolute path, so OUT_DIR must stay unset.
export AOSP_OUT="${AOSP_OUT:-$AOSP_WORK/out}"

# --- Build ------------------------------------------------------------------
export AOSP_IMAGE="${AOSP_IMAGE:-aosp-build:ubuntu24.04}"
# Devices:  virtio_x86_64      the QEMU VM                      (comes with the source tree)
#           virtio_x86_64_car  the QEMU VM, Android Automotive  (device/local/, this project)
#           tm1709             the notebook                     (device/xiaomi/, this project)
#           tm1709_car         the notebook, Android Automotive (device/xiaomi/, this project)
export AOSP_DEVICE="${AOSP_DEVICE:-virtio_x86_64}"
export AOSP_VARIANT="${AOSP_VARIANT:-userdebug}"

# VM disks, sockets and logs. Each variant of the VM device has its own directory
# (virtio_x86_64_car -> vm-car), because its system and user data differ. Keep the path
# short: QEMU's socket paths must stay under 108 bytes.
if [[ -z "${VM_DIR:-}" ]]; then
    if [[ "$AOSP_DEVICE" == virtio_x86_64_* ]]; then
        VM_DIR="$AOSP_WORK/vm-${AOSP_DEVICE#virtio_x86_64_}"
    else
        VM_DIR="$AOSP_WORK/vm"
    fi
fi
export VM_DIR
# The AOSP product that build-aosp.sh builds. For the VM it is this project's own product
# (device/local/products/aosp_vm_x86_64.mk): LineageOS's aosp_virtio_x86_64 plus the settings
# an AOSP product needs to build in the LineageOS tree.
if [[ -z "${AOSP_PRODUCT:-}" ]]; then
    if [[ "$AOSP_DEVICE" == virtio_x86_64 ]]; then
        AOSP_PRODUCT=aosp_vm_x86_64
    else
        AOSP_PRODUCT="aosp_$AOSP_DEVICE"
    fi
fi
export AOSP_PRODUCT
if [[ -n "${AOSP_IN_CONTAINER:-}" ]]; then
    unset OUT_DIR OUT_DIR_COMMON_BASE
    export PRODUCT_OUT_DIR="$AOSP_SRC/out/target/product/$AOSP_DEVICE"
else
    export PRODUCT_OUT_DIR="$AOSP_OUT/target/product/$AOSP_DEVICE"
fi

die() { echo "ERROR: $*" >&2; exit 1; }

require_container() {
    [[ -n "${AOSP_IN_CONTAINER:-}" ]] || die "run this inside the build container: scripts/container.sh scripts/$(basename "$0")"
}

# The device makefiles build the kernel from source whenever kernel/virt/virtio/Makefile
# exists, and only lineage_* products can do that. For an AOSP product the Makefile is
# therefore renamed (hidden), which makes the makefiles take the prebuilt kernel. The
# directory itself must stay: the build runs `repo manifest -r`, which fails when a project
# directory is missing. (Earlier versions of these scripts moved the whole directory to
# $KERNEL_STASH; kernel_source_restore_dir undoes that.)
kernel_source_restore_dir() {
    if [[ -d "$KERNEL_STASH" && ! -e "$AOSP_SRC/kernel/virt/virtio" ]]; then
        echo "=== moving the kernel source back from $KERNEL_STASH ==="
        mkdir -p "$AOSP_SRC/kernel/virt"
        mv "$KERNEL_STASH" "$AOSP_SRC/kernel/virt/virtio"
    fi
}

kernel_source_show() {
    local k="$AOSP_SRC/kernel/virt/virtio"
    kernel_source_restore_dir
    if [[ -f "$k/Makefile.parked" && ! -e "$k/Makefile" ]]; then
        echo "=== kernel source: restoring Makefile ==="
        mv "$k/Makefile.parked" "$k/Makefile"
    fi
}

kernel_source_hide() {
    local k="$AOSP_SRC/kernel/virt/virtio"
    kernel_source_restore_dir
    if [[ -f "$k/Makefile" ]]; then
        echo "=== kernel source: hiding Makefile (renamed to Makefile.parked) ==="
        mv "$k/Makefile" "$k/Makefile.parked"
    fi
}

# Configuration kept in this project is copied into the source tree before a build, so the
# project stays the place where it is edited: this project's products (device/local/products)
# and every device configuration it has (device/<vendor>/<device>). All of them are
# installed each time, because they build on each other: tm1709_car includes tm1709.
# Devices that come with the source tree (virtio_x86_64) are not touched.
install_project_device() {
    local project d rel
    project="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    for d in "$project"/device/*/*; do
        [[ -f "$d/AndroidProducts.mk" ]] || continue
        rel="${d#"$project"/}"
        echo "=== installing $rel from the project into the source tree ==="
        mkdir -p "$AOSP_SRC/$rel"
        rsync -a --delete "$d"/ "$AOSP_SRC/$rel"/
    done
}
