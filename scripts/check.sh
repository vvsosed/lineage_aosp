#!/usr/bin/env bash
# Checks of this repository that need no device. Host side.
#
#   scripts/check.sh             syntax of every script, and the tests that need only this
#                                repository (seconds)
#   scripts/check.sh --tree      + the tests that read the source tree or Lenovo's firmware, or
#                                start the build container (about two minutes)
#   scripts/check.sh --images    + the tests that read the build output (the tablet's products,
#                                the notebook's Wi-Fi module)
#   scripts/check.sh --all       all three
#
# One line per check: ok, FAIL (with the log's last line and where the log is) or skip (with
# what is missing). The exit code is the number of failures. tests/README.md lists every test,
# also those for a VM, the notebook or the tablet, which this script never runs.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(dirname "$here")"
cd "$repo" || exit 1
# shellcheck source=scripts/env.sh
source "$here/env.sh"

tree= images=
for a in "$@"; do
    case "$a" in
        --tree) tree=1 ;;
        --images) images=1 ;;
        --all) tree=1; images=1 ;;
        *) echo "usage: $(basename "$0") [--tree] [--images] [--all]" >&2; exit 2 ;;
    esac
done

logs="$(mktemp -d)"
fails=0 n=0
ok()   { printf 'ok    %s\n' "$1"; }
skip() { printf 'skip  %s (%s)\n' "$1" "$2"; }
bad()  { printf 'FAIL  %s: %s\n' "$1" "$2"; fails=$((fails + 1)); }

# run NAME COMMAND...: the command's exit code decides; its output goes to a log.
run() {
    local name="$1"; shift
    n=$((n + 1))
    local log="$logs/$n.log"
    if "$@" > "$log" 2>&1 < /dev/null; then ok "$name"
    else bad "$name" "exit $?: $(grep -v '^$' "$log" | tail -n 1 | cut -c1-120)  [$log]"; fi
}

# --- Syntax ------------------------------------------------------------------
# Every shell script here is bash, except the ones that run on a device (Android's sh).
mapfile -t sh_files < <(git ls-files -co --exclude-standard -- 'scripts/*.sh' 'tests/*.sh' 'tests/**/*.sh' 'device/**/*.sh' 'docs/**/*.sh' | sort -u)
bad_sh=()
for f in "${sh_files[@]}"; do bash -n "$f" 2>/dev/null || bad_sh+=("$f"); done
(( ${#bad_sh[@]} )) && bad "shell syntax (${#sh_files[@]} files)" "${bad_sh[*]}" || ok "shell syntax (${#sh_files[@]} files)"

mapfile -t py_files < <(git ls-files -co --exclude-standard -- 'scripts/*.py' 'tests/*.py' 'tests/**/*.py' 'device/**/*.py' 'docs/**/*.py' | sort -u)
bad_py=()
for f in "${py_files[@]}"; do
    python3 -I -c 'import ast, sys; ast.parse(open(sys.argv[1]).read(), sys.argv[1])' "$f" 2>/dev/null || bad_py+=("$f")
done
(( ${#bad_py[@]} )) && bad "python syntax (${#py_files[@]} files)" "${bad_py[*]}" || ok "python syntax (${#py_files[@]} files)"

# A patch file must be one that `git apply` can read: checked without the tree.
bad_patch=()
mapfile -t patches < <(git ls-files -co --exclude-standard -- 'patches/**/*.patch')
for p in "${patches[@]}"; do git apply --numstat "$p" > /dev/null 2>&1 || bad_patch+=("$p"); done
(( ${#bad_patch[@]} )) && bad "patch files (${#patches[@]})" "${bad_patch[*]}" || ok "patch files readable by git apply (${#patches[@]})"

# The serial number of the tablet must never be in a file (CLAUDE.md): if a tablet is on adb
# now, look for its serial.
if command -v adb > /dev/null; then
    while read -r s state; do
        [[ "$state" == device && ${#s} -ge 6 ]] || continue
        hits="$(git grep -l -F -- "$s" 2>/dev/null; git ls-files -o --exclude-standard -z | xargs -0 -r grep -l -F -- "$s" 2>/dev/null)"
        [[ -z "$hits" ]] && ok "no serial number of a connected device in the files" \
            || bad "a connected device's serial number is in" "$(tr '\n' ' ' <<<"$hits")"
    done < <(adb devices 2>/dev/null | tail -n +2)
fi

# --- Tests that need only this repository --------------------------------------
T=tests/tablet
run "tab-flash.sh against stand-in adb and fastboot"   "$T/port/test-tab-flash.sh"
run "tab-flash.sh without system/build.prop"           "$T/car/test-tab-flash-nobuildprop.sh"
run "tab-check.sh against canned answers"              "$T/port/test-tab-check.sh"
run "tab-apps.sh against stand-ins"                    "$T/apps/test-tab-apps.sh"
run "install_project_device"                           "$T/port/test-install-device.sh"
run "sync-projects.sh"                                 "$T/port/test-sync-projects.sh"
run "device/arm64_tablet/J606L structure"                    "$T/port/test-device-folder.sh"
run "microg.mk in a stand-in tree"                     "$T/apps/test-microg-mk.sh"
if command -v gcc > /dev/null; then run "amplifier library against stand-ins" "$T/port/test-amplifier.sh"
else skip "amplifier library against stand-ins" "no gcc"; fi
run "collect-hw.sh against stand-ins"                  tests/hardware/test-collect-hw.sh
run "local.env and the folders of a PC"                tests/settings/test-settings.sh
run "sync.sh on a new PC, against stand-ins"           tests/settings/test-first-sync.sh
run "build-kernel.sh compiles a patched kernel source"  tests/settings/test-kernel-patches.sh
run "disk-usage.py against a made-up working folder"   python3 -I tests/space/test-disk-usage.py
run "text-to-speech engine: its files reach the tree"  tests/notebook/speech/test-install-speech.sh
run "speech-files.sh takes only a complete set"         tests/notebook/speech/test-speech-files.sh
if command -v g++ > /dev/null; then run "debug panel: its service"  tests/notebook/debugpanel/test-helper.sh
else skip "debug panel: its service" "no g++"; fi
if command -v javac > /dev/null; then run "debug panel: reading logs and exits" tests/notebook/debugpanel/test-text.sh
else skip "debug panel: reading logs and exits" "no javac"; fi
if command -v sfdisk > /dev/null; then run "card-write.sh: which disks it takes" tests/image/test-card-write.sh
else skip "card-write.sh: which disks it takes" "no sfdisk"; fi

# --- Tests that read the source tree or the firmware, or start the container ---
if [[ -n "$tree" ]]; then
    if [[ -z "$AOSP_SRC" ]]; then skip "sensor axes turn" "AOSP_ROOT is not set (local.env.example)"
    elif [[ -f "$AOSP_SRC/frameworks/native/services/sensorservice/SensorAxesTurn.h" ]]; then
        run "sensor axes turn (the header in the source tree)" "$T/car/axes/axes-test.sh"
    else skip "sensor axes turn" "no SensorAxesTurn.h in $AOSP_SRC: patch frameworks/native/0001 not applied"; fi
    if [[ -d "$AOSP_TAB/S320435/images" ]] && command -v dtc > /dev/null; then run "stock-dtb.py" "$T/port/test-stock-dtb.sh"
    else skip "stock-dtb.py" "needs $AOSP_TAB/S320435/images and dtc"; fi
    fw="${TAB_FIRMWARE_ZIP:-$(dirname "$repo")/lenovo-tab/firmware/TB-J606L_S320435_250303_ROW.zip}"
    if [[ -f "$fw" ]]; then run "tab-firmware.sh refusals" "$T/port/test-tab-firmware.sh"
    else skip "tab-firmware.sh refusals" "no firmware zip: set TAB_FIRMWARE_ZIP"; fi
    if [[ -z "$AOSP_SRC" ]]; then skip "container tests (3)" "AOSP_ROOT is not set (local.env.example)"
    elif docker image inspect "$AOSP_IMAGE" > /dev/null 2>&1; then
        run "build switches reach the container"       "$T/port/test-permissive-switch.sh"
        run "install_project_apps (in the container)"  scripts/container.sh bash "$repo/$T/apps/test-install-project-apps.sh"
        run "configuration of lineage_J606L_car and lineage_J606L" "$T/car/test-car-config.sh"
    else skip "container tests (3)" "no Docker image $AOSP_IMAGE"; fi
fi

# --- Tests that read the build output ------------------------------------------
if [[ -n "$images" ]]; then
    if [[ -n "$AOSP_SRC" && -f "$AOSP_OUT/target/product/tm1709_car/vendor_dlkm/lib/modules/rtw88_pci.ko" ]] && command -v objdump > /dev/null; then
        run "notebook image: Wi-Fi closed before the chip sleeps" tests/notebook/wifi/test-shutdown-module.sh
    else skip "notebook image: Wi-Fi module" "needs AOSP_ROOT, the build output of tm1709_car and objdump"; fi
    if [[ -n "$AOSP_SRC" && -d "$AOSP_OUT/target/product/tm1709_car/vendor_dlkm/lib/modules" ]] && command -v modinfo > /dev/null; then
        run "x86_64 PC image: drivers and firmware of the Intel NUCs" python3 -I tests/image/test-intel-pc-image.py
    else skip "x86_64 PC image: drivers of the Intel NUCs" "needs AOSP_ROOT, the build output of tm1709_car and modinfo"; fi
    tab="$AOSP_OUT/target/product/J606L" car="$AOSP_OUT/target/product/J606L_car"
    if [[ -f "$tab/vendor.img" ]]; then
        for t in test-build-outputs.sh test-display-patch.sh test-resource-default.sh test-qos-to-driver.sh \
                 test-no-sdm-extension.sh test-enforcing-policy.sh test-iwlan-overlay.sh test-audio-client-wait.sh; do
            run "tablet image: ${t%.sh}" "$T/port/$t"
        done
        run "tablet image: every vendor library present" python3 -I "$T/port/test-vendor-needed.py"
        run "tablet image: microG"                       "$T/apps/test-microg-image.sh"
        run "tablet image: FFmpeg codec service"         "$T/ffmpeg/test-ffmpeg-image.sh"
    else skip "tablet image tests (11)" "no build output in $tab"; fi
    if [[ -f "$car/vendor.img" && -f "$tab/vendor.img" ]]; then run "car image (71 checks)" "$T/car/test-car-image.sh"
    else skip "car image" "needs the build output of J606L_car and J606L"; fi
    if [[ -n "$AOSP_SRC" && -f "$AOSP_OUT/host/linux-x86/framework/apksigner.jar" ]]; then
        run "tab-apps.sh with the real apksigner and a forged APK" "$T/apps/test-tab-apps-real-signers.sh"
    else skip "tab-apps.sh with the real apksigner" "needs AOSP_ROOT (local.env.example) and apksigner.jar in the build output"; fi
fi

echo "failures: $fails"
(( fails )) || rm -rf "$logs"
exit "$fails"
