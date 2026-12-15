#!/usr/bin/env bash
# Task 5: install_project_device (scripts/env.sh) puts the tablet's device folder into the
# source tree only for AOSP_DEVICE=J606L (and its car variant J606L_car, which also needs the
# vendor folder visible) and takes it out for every other device; the other
# device folders are installed for every device, as before. Since 2026-12-15 the folders are
# named by machine (device/arm64_tablet, device/x86_64_pc, device/vm, device/shared), while
# the tablet's vendor folder keeps its maker's name (vendor/lenovo/J606L). Runs against a
# stand-in project and tree in a temporary directory.
set -u
env_sh="${1:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)/scripts/env.sh}"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
fails=0
fail() { echo "FAIL $*"; fails=$((fails+1)); }
mkdir -p "$w/project/scripts" "$w/tree"
cp "$env_sh" "$w/project/scripts/env.sh"
for d in arm64_tablet/J606L arm64_tablet/J606L_car x86_64_pc/tm1709 x86_64_pc/tm1709_car vm/virtio_x86_64_car vm/products; do
    mkdir -p "$w/project/device/$d/sub"
    echo "x" > "$w/project/device/$d/AndroidProducts.mk"
    echo "$d" > "$w/project/device/$d/sub/Android.bp"
done
# Product parts with no product of their own (no AndroidProducts.mk): installed all the same.
mkdir -p "$w/project/device/shared/products/rro"
echo "rro" > "$w/project/device/shared/products/rro/Android.bp"
# The apps folder is install_project_apps' alone, which copies it only with the APK files.
mkdir -p "$w/project/device/shared/apps/google"
echo "apps" > "$w/project/device/shared/apps/google/Android.bp"
# The tablet's proprietary files (tab-extract.sh) and another device's vendor folder.
mkdir -p "$w/tree/vendor/lenovo/J606L/proprietary" "$w/tree/vendor/xiaomi/tm1709"
echo bp > "$w/tree/vendor/lenovo/J606L/Android.bp"; echo blob > "$w/tree/vendor/lenovo/J606L/proprietary/f"
echo bp > "$w/tree/vendor/xiaomi/tm1709/Android.bp"
vendor_intact() { [[ "$(cat "$w/tree/vendor/lenovo/J606L/Android.bp" "$w/tree/vendor/lenovo/J606L/proprietary/f" 2>/dev/null)" == $'bp\nblob' ]]; }
install_for() {   # $1 = AOSP_DEVICE
    ( export AOSP_SRC="$w/tree" AOSP_DEVICE="$1"; source "$w/project/scripts/env.sh"; install_project_device ) > "$w/out.$1" 2>&1
}
always_installed() {   # $1 = label
    local d
    for d in x86_64_pc/tm1709 x86_64_pc/tm1709_car vm/virtio_x86_64_car vm/products; do
        [[ -f "$w/tree/device/$d/sub/Android.bp" ]] || fail "$1: device/$d not installed"
    done
    [[ -f "$w/tree/device/shared/products/rro/Android.bp" ]] || fail "$1: device/shared/products not installed"
    [[ -e "$w/tree/device/shared/apps" ]] && fail "$1: device/shared/apps installed (install_project_apps' folder)"
    [[ -e "$w/tree/vendor/arm64_tablet" ]] && fail "$1: made vendor/arm64_tablet (the vendor folder is vendor/lenovo)"
}

# 1. Notebook first, on a tree without the tablet's folder: the tablet's folder stays out,
#    and its vendor folder is hidden from Soong's and Kati's finder, its files untouched.
install_for tm1709_car || fail "tm1709_car on a clean tree: exit $?"
always_installed tm1709_car
[[ -e "$w/tree/device/arm64_tablet/J606L" ]] && fail "tm1709_car: device/arm64_tablet/J606L installed"
[[ -e "$w/tree/device/arm64_tablet/J606L_car" ]] && fail "tm1709_car: device/arm64_tablet/J606L_car installed"
[[ -e "$w/tree/vendor/lenovo/J606L/.find-ignore" ]] || fail "tm1709_car: vendor/lenovo/J606L not hidden"
vendor_intact || fail "tm1709_car: vendor/lenovo/J606L's files changed"
[[ -e "$w/tree/vendor/xiaomi/tm1709/.find-ignore" ]] && fail "tm1709_car: another device's vendor folder hidden"

# 2. The tablet: its folder and all the others, its vendor folder visible again.
install_for J606L || fail "J606L: exit $?"
always_installed J606L
[[ -f "$w/tree/device/arm64_tablet/J606L/sub/Android.bp" ]] || fail "J606L: device/arm64_tablet/J606L not installed"
[[ -e "$w/tree/device/arm64_tablet/J606L_car" ]] && fail "J606L: device/arm64_tablet/J606L_car installed"
[[ -e "$w/tree/vendor/lenovo/J606L/.find-ignore" ]] && fail "J606L: vendor/lenovo/J606L still hidden"
vendor_intact || fail "J606L: vendor/lenovo/J606L's files changed"

# 3. The notebook again: the tablet's folder is taken out of the tree, its parent stays.
echo stale > "$w/tree/device/arm64_tablet/J606L/stale-file"
install_for tm1709_car || fail "tm1709_car after J606L: exit $?"
[[ -e "$w/tree/device/arm64_tablet/J606L" ]] && fail "tm1709_car after J606L: device/arm64_tablet/J606L still in the tree"
[[ -d "$w/tree/device/arm64_tablet" ]] || fail "tm1709_car after J606L: device/arm64_tablet removed too"
grep -q 'taking device/arm64_tablet/J606L out of the source tree' "$w/out.tm1709_car" \
    || fail "tm1709_car after J606L: no line saying the folder was taken out"
grep -q 'hiding vendor/lenovo/J606L from the build' "$w/out.tm1709_car" \
    || fail "tm1709_car after J606L: no line naming vendor/lenovo/J606L as hidden"
always_installed "tm1709_car after J606L"
[[ -e "$w/tree/vendor/lenovo/J606L/.find-ignore" ]] || fail "tm1709_car after J606L: vendor/lenovo/J606L not hidden"
vendor_intact || fail "tm1709_car after J606L: vendor/lenovo/J606L's files changed"

# 3a. The tablet's car product, after the notebook hid the vendor folder: both tablet folders
#     in the tree, the vendor folder visible again (the car product builds on its files).
install_for J606L_car || fail "J606L_car after tm1709_car: exit $?"
always_installed "J606L_car after tm1709_car"
for d in J606L J606L_car; do
    [[ -f "$w/tree/device/arm64_tablet/$d/sub/Android.bp" ]] || fail "J606L_car: device/arm64_tablet/$d not installed"
done
[[ -e "$w/tree/vendor/lenovo/J606L/.find-ignore" ]] && fail "J606L_car: vendor/lenovo/J606L still hidden"
grep -q 'vendor/lenovo/J606L visible to the build again' "$w/out.J606L_car" \
    || fail "J606L_car: no line saying vendor/lenovo/J606L is visible again"
vendor_intact || fail "J606L_car: vendor/lenovo/J606L's files changed"

# 3b. No vendor folder (before tab-extract.sh ran): none is made just to hide it.
rm -rf "$w/tree/vendor/lenovo"
install_for tm1709_car || fail "tm1709_car without a vendor folder: exit $?"
[[ -e "$w/tree/vendor/lenovo/J606L" ]] && fail "tm1709_car made vendor/lenovo/J606L"

# 4. The project's own copy is never touched.
[[ -f "$w/project/device/arm64_tablet/J606L/sub/Android.bp" ]] || fail "the project's device/arm64_tablet/J606L was changed"

echo "failures: $fails"
exit "$fails"
