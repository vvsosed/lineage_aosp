#!/usr/bin/env bash
# Task 5: install_project_device (scripts/env.sh) puts the tablet's device folder into the
# source tree only for AOSP_DEVICE=J606L and takes it out for every other device; the other
# device folders are installed for every device, as before. Runs against a stand-in project
# and tree in a temporary directory.
set -u
env_sh="${1:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)/scripts/env.sh}"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
fails=0
fail() { echo "FAIL $*"; fails=$((fails+1)); }
mkdir -p "$w/project/scripts" "$w/tree"
cp "$env_sh" "$w/project/scripts/env.sh"
for d in lenovo/J606L xiaomi/tm1709 xiaomi/tm1709_car local/virtio_x86_64_car; do
    mkdir -p "$w/project/device/$d/sub"
    echo "x" > "$w/project/device/$d/AndroidProducts.mk"
    echo "$d" > "$w/project/device/$d/sub/Android.bp"
done
mkdir -p "$w/project/device/local/products"      # no AndroidProducts.mk: never installed
# The tablet's proprietary files (tab-extract.sh) and another device's vendor folder.
mkdir -p "$w/tree/vendor/lenovo/J606L/proprietary" "$w/tree/vendor/xiaomi/tm1709"
echo bp > "$w/tree/vendor/lenovo/J606L/Android.bp"; echo blob > "$w/tree/vendor/lenovo/J606L/proprietary/f"
echo bp > "$w/tree/vendor/xiaomi/tm1709/Android.bp"
vendor_intact() { [[ "$(cat "$w/tree/vendor/lenovo/J606L/Android.bp" "$w/tree/vendor/lenovo/J606L/proprietary/f" 2>/dev/null)" == $'bp\nblob' ]]; }
install_for() {   # $1 = AOSP_DEVICE
    ( export AOSP_SRC="$w/tree" AOSP_DEVICE="$1"; source "$w/project/scripts/env.sh"; install_project_device ) > "$w/out.$1" 2>&1
}

# 1. Notebook first, on a tree without the tablet's folder: the tablet's folder stays out,
#    and its vendor folder is hidden from Soong's and Kati's finder, its files untouched.
install_for tm1709_car || fail "tm1709_car on a clean tree: exit $?"
for d in xiaomi/tm1709 xiaomi/tm1709_car local/virtio_x86_64_car; do
    [[ -f "$w/tree/device/$d/sub/Android.bp" ]] || fail "tm1709_car: device/$d not installed"
done
[[ -e "$w/tree/device/lenovo/J606L" ]] && fail "tm1709_car: device/lenovo/J606L installed"
[[ -e "$w/tree/device/local/products" ]] && fail "a folder without AndroidProducts.mk installed"
[[ -e "$w/tree/vendor/lenovo/J606L/.find-ignore" ]] || fail "tm1709_car: vendor/lenovo/J606L not hidden"
vendor_intact || fail "tm1709_car: vendor/lenovo/J606L's files changed"
[[ -e "$w/tree/vendor/xiaomi/tm1709/.find-ignore" ]] && fail "tm1709_car: another device's vendor folder hidden"

# 2. The tablet: its folder and all the others, its vendor folder visible again.
install_for J606L || fail "J606L: exit $?"
for d in lenovo/J606L xiaomi/tm1709 xiaomi/tm1709_car local/virtio_x86_64_car; do
    [[ -f "$w/tree/device/$d/sub/Android.bp" ]] || fail "J606L: device/$d not installed"
done
[[ -e "$w/tree/vendor/lenovo/J606L/.find-ignore" ]] && fail "J606L: vendor/lenovo/J606L still hidden"
vendor_intact || fail "J606L: vendor/lenovo/J606L's files changed"

# 3. The notebook again: the tablet's folder is taken out of the tree, its parent stays.
echo stale > "$w/tree/device/lenovo/J606L/stale-file"
install_for tm1709_car || fail "tm1709_car after J606L: exit $?"
[[ -e "$w/tree/device/lenovo/J606L" ]] && fail "tm1709_car after J606L: device/lenovo/J606L still in the tree"
[[ -d "$w/tree/device/lenovo" ]] || fail "tm1709_car after J606L: device/lenovo removed too"
grep -q 'taking device/lenovo/J606L out of the source tree' "$w/out.tm1709_car" \
    || fail "tm1709_car after J606L: no line saying the folder was taken out"
for d in xiaomi/tm1709 xiaomi/tm1709_car; do
    [[ -f "$w/tree/device/$d/sub/Android.bp" ]] || fail "tm1709_car after J606L: device/$d missing"
done
[[ -e "$w/tree/vendor/lenovo/J606L/.find-ignore" ]] || fail "tm1709_car after J606L: vendor/lenovo/J606L not hidden"
vendor_intact || fail "tm1709_car after J606L: vendor/lenovo/J606L's files changed"

# 3b. No vendor folder (before tab-extract.sh ran): none is made just to hide it.
rm -rf "$w/tree/vendor/lenovo"
install_for tm1709_car || fail "tm1709_car without a vendor folder: exit $?"
[[ -e "$w/tree/vendor/lenovo/J606L" ]] && fail "tm1709_car made vendor/lenovo/J606L"

# 4. The project's own copy is never touched.
[[ -f "$w/project/device/lenovo/J606L/sub/Android.bp" ]] || fail "the project's device/lenovo/J606L was changed"

echo "failures: $fails"
exit "$fails"
