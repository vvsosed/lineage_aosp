#!/usr/bin/env bash
# Final review item 4: device/arm64_tablet/J606L/microg.mk read by GNU make in a stand-in tree.
# With device/shared/apps/google/Android.bp present: both microG modules and the arm64 libraries
# beside the APK. Without it (install_project_apps found not all three APK files): make stops
# with an error naming $AOSP_WORK/apps, instead of a tablet image without microG, which would
# break Maps and YouTube on the tablet after a flash.
set -u
project="${1:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)}"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
fails=0; fail() { echo "FAIL $*"; fails=$((fails+1)); }
mkdir -p "$w/tree/device/arm64_tablet/J606L"
command cp -f "$project/device/arm64_tablet/J606L/microg.mk" "$w/tree/device/arm64_tablet/J606L/" 2>/dev/null || fail "no microg.mk"
cat > "$w/tree/harness.mk" <<'EOF2'
TARGET_COPY_OUT_PRODUCT := product
include device/arm64_tablet/J606L/microg.mk
$(info PACKAGES=$(strip $(PRODUCT_PACKAGES)))
$(info COPY=$(strip $(PRODUCT_COPY_FILES)))
all: ;@:
EOF2
mkdir -p "$w/tree/device/shared/apps/google/microg-lib/arm64"
touch "$w/tree/device/shared/apps/google/Android.bp" "$w/tree/device/shared/apps/google/microg-lib/arm64/"{a,b}.so
out="$(make -s -C "$w/tree" -f harness.mk 2>&1)"; rc=$?; echo "$out" | sed 's/^/  present: /'
[[ $rc == 0 ]] || fail "present: make exit $rc"
grep -q '^PACKAGES=MicrogServicesPrebuilt MicrogCompanionPrebuilt$' <<<"$out" || fail "present: packages"
grep -q 'device/shared/apps/google/microg-lib/arm64/a.so:product/app/MicrogServicesPrebuilt/lib/arm64/a.so' <<<"$out" || fail "present: a.so not copied"
grep -q 'microg-lib/arm64/b.so:product/app/MicrogServicesPrebuilt/lib/arm64/b.so' <<<"$out" || fail "present: b.so not copied"

rm -rf "$w/tree/device/shared/apps"
out="$(make -s -C "$w/tree" -f harness.mk 2>&1)"; rc=$?; echo "$out" | sed 's/^/  absent: /'
[[ $rc != 0 ]] || fail "absent: make went on (exit 0): a tablet image without microG"
grep -q 'aosp/apps' <<<"$out" || fail "absent: the error does not say where the files go"
echo "failures: $fails"; exit "$fails"
