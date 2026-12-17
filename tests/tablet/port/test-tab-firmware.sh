#!/usr/bin/env bash
# Refusal tests for scripts/tab-firmware.sh. Each case must fail with a message naming the
# problem and leave nothing in the output directory.
set -u
repo="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
# Lenovo's firmware file, by default in the lenovo-tab project beside this repository.
real="${TAB_FIRMWARE_ZIP:-$(dirname "$repo")/lenovo-tab/firmware/TB-J606L_S320435_250303_ROW.zip}"
t="$(mktemp -d)"
fails=0

check() {   # name, expected word in the message, command...
    local name="$1" word="$2"; shift 2
    local out rc
    out="$(AOSP_TAB="$t/tab" "$@" 2>&1)"; rc=$?
    if [[ $rc -eq 0 ]]; then echo "FAIL $name: exit 0"; fails=$((fails+1)); return; fi
    if [[ "$out" != *"$word"* ]]; then echo "FAIL $name: message lacks '$word': $out"; fails=$((fails+1)); return; fi
    if [[ -n "$(find "$t/tab" -mindepth 1 2>/dev/null | head -1)" ]]; then
        echo "FAIL $name: left files in $t/tab"; fails=$((fails+1)); return
    fi
    echo "ok   $name: $(echo "$out" | tail -1)"
}

# 1. The real zip under another version's name.
mkdir "$t/a"; ln -s "$real" "$t/a/TB-J606L_S320421_241113_ROW.zip"
check "other version" "S320435" "$repo/scripts/tab-firmware.sh" "$t/a/TB-J606L_S320421_241113_ROW.zip"

# 2 and 3. Small stand-in zips with the real name: without super_5.img, and complete but with
# contents that are no ext4 images.
mkfake() {  # dir, entries to leave out...
    python3 -I - "$@" <<'EOF'
import sys, zipfile
d, leave = sys.argv[1], set(sys.argv[2:])
names = ['boot.img', 'dtbo.img', 'recovery.img', 'vbmeta.img', 'vbmeta_system.img',
         'NON-HLOS.bin', 'dspso.bin', 'BTFM.bin'] + [f'super_{i}.img' for i in range(1, 6)]
with zipfile.ZipFile(f'{d}/TB-J606L_S320435_250303_ROW.zip', 'w') as z:
    for n in names:
        if n not in leave:
            z.writestr(f'TB-J606L_S320435_250303_ROW/image/{n}', b'x' * 4096)
EOF
}
mkdir "$t/b"; mkfake "$t/b" super_5.img
check "missing super_5" "super_5.img" "$repo/scripts/tab-firmware.sh" "$t/b/TB-J606L_S320435_250303_ROW.zip"
mkdir "$t/c"; mkfake "$t/c"
check "not ext4" "super_2.img" "$repo/scripts/tab-firmware.sh" "$t/c/TB-J606L_S320435_250303_ROW.zip"

rm -rf "$t"
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
[[ ! -e "$AOSP_TAB" ]] || echo "note: $AOSP_TAB exists (made by a real run, not by these tests)"
echo "failures: $fails"
exit $fails
