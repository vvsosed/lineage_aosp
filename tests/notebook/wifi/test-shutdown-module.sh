#!/usr/bin/env bash
# patches/kernel/virt/virtio/0001: does the compiled Wi-Fi module close its interfaces before it
# puts the chip to sleep? The Android stage takes the kernel ready-made, so a patch in the source
# tree alone says nothing: this reads the machine code of the published module and of the one in
# the notebook's build output. Host side, read only; needs objdump (x86).
#   tests/notebook/wifi/test-shutdown-module.sh [FILE.ko...]   (exit code = failures)
set -u
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
fails=0
files=("$@")
if (( ! ${#files[@]} )); then
    require_source
    files=("$AOSP_SRC/device/virt/kernel-virtio/6.18-tm1709/x86_64/rtw88_pci.ko"
           "$AOSP_OUT/target/product/tm1709_car/vendor_dlkm/lib/modules/rtw88_pci.ko")
fi
want="rtnl_lock cfg80211_shutdown_all_interfaces rtnl_unlock pci_set_power_state"
for f in "${files[@]}"; do
    # The calls of rtw_pci_shutdown in their order, from the relocations.
    got="$(objdump -dr --disassemble=rtw_pci_shutdown "$f" 2>/dev/null \
        | grep -oE 'R_X86_64_PL(T)?32[[:space:]]+[A-Za-z0-9_]+' | awk '{print $2}' \
        | grep -xE "${want// /|}" | tr '\n' ' ')"
    if [[ "$got" == "$want " ]]; then echo "ok   $f"
    else echo "FAIL $f: rtw_pci_shutdown calls '${got% }', not '$want'"; fails=$((fails + 1)); fi
done
echo "failures: $fails"
exit "$fails"
