#!/usr/bin/env bash
# scripts/build-kernel.sh: a patch to the kernel source (patches/kernel/virt/virtio/) is in the
# tree when the kernel is compiled. Until 2026-12-17 only build-aosp.sh applied the patches, and
# that stage takes the kernel ready-made: a kernel patch would never have reached a device. They
# go in after breakfast, which on a new PC downloads the kernel source.
# In a copy of scripts/ with a tree of its own; the build's functions are stand-ins.
# Host side:  tests/settings/test-kernel-patches.sh   (exit code = failures)
set -u
repo="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
cd "$w" || exit 1
fails=0
fail() { echo "FAIL $*"; fails=$((fails + 1)); }
src="$w/disk/lineage-24.0"
mkdir -p "$w/project/patches/kernel/virt/virtio" "$w/home" "$src/build"
cp -r "$repo/scripts" "$w/project/"                         # without local.env and the real patches
cat > "$w/project/patches/kernel/virt/virtio/0001-test.patch" <<'PATCH'
--- a/driver.c
+++ b/driver.c
@@ -1 +1 @@
-old
+new
PATCH
cat > "$src/build/envsetup.sh" <<'ENV'
breakfast() {    # what roomservice does on a new PC: the kernel source arrives here
    [ -d kernel/virt/virtio ] && return 0
    mkdir -p kernel/virt/virtio && echo old > kernel/virt/virtio/driver.c && echo all: > kernel/virt/virtio/Makefile
    git -C kernel/virt/virtio init -q
}
m() {
    echo "compiled: $(cat kernel/virt/virtio/driver.c)" >> "$LOG"
    d="$PRODUCT_OUT_DIR/kernel-virtio/6.18/x86_64"
    mkdir -p "$d" && echo kernel > "$d/kernel"
}
get_build_var() { echo device/virt/kernel-virtio/6.18-tm1709/x86_64; }
ENV
stage() {   # every folder is named here, all below $w
    : > "$w/log"
    env -i PATH="$PATH" HOME="$w/home" LOG="$w/log" AOSP_IN_CONTAINER=1 AOSP_DEVICE=tm1709 \
        AOSP_ROOT="$w/disk" AOSP_WORK="$w/work" \
        bash "$w/project/scripts/build-kernel.sh" > "$w/stdout" 2>&1
}
for time in first second; do
    stage || fail "the $time kernel stage: exit $?: $(tail -n 1 "$w/stdout")"
    [[ "$(cat "$w/log")" == "compiled: new" ]] || fail "the $time kernel stage compiled the source without the patch ($(cat "$w/log"))"
done
[[ -f "$src/device/virt/kernel-virtio/6.18-tm1709/x86_64/kernel" ]] || fail "no kernel published"
echo "failures: $fails"
exit "$fails"
