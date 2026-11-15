#!/usr/bin/env bash
# Create the VM's disks from the built disk image. Runs on the host.
#   scripts/vm-create.sh            create the VM (refuses if it already exists)
#   scripts/vm-create.sh --force    recreate it: WIPES the system disk, userdata and UEFI variables
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$here/scripts/env.sh"

force=0
[[ "${1:-}" == "--force" ]] && force=1

img="$PRODUCT_OUT_DIR/disk-vda.img"
ovmf_vars="${OVMF_VARS:-/usr/share/edk2/x64/OVMF_VARS.4m.fd}"
userdata_size="${VM_USERDATA_SIZE:-16G}"

[[ -f "$img" ]] || die "no disk image at $img; run the build first"
[[ -f "$ovmf_vars" ]] || die "OVMF variable store not found at $ovmf_vars (set OVMF_VARS)"

mkdir -p "$VM_DIR"
if [[ -e "$VM_DIR/vda.qcow2" && $force -eq 0 ]]; then
    die "$VM_DIR/vda.qcow2 exists; use --force to recreate the VM (this wipes it)"
fi
[[ ! -S "$VM_DIR/qmp.sock" ]] || ! pgrep -f "$VM_DIR/qmp.sock" >/dev/null || die "the VM appears to be running; stop it first"

echo "system disk:  $img -> $VM_DIR/vda.qcow2"
qemu-img convert -O qcow2 "$img" "$VM_DIR/vda.qcow2"

echo "userdata:     $VM_DIR/vdb.qcow2 ($userdata_size, empty; Android formats it on first boot)"
qemu-img create -q -f qcow2 "$VM_DIR/vdb.qcow2" "$userdata_size"

echo "UEFI vars:    $VM_DIR/OVMF_VARS.fd"
cp "$ovmf_vars" "$VM_DIR/OVMF_VARS.fd"
chmod u+w "$VM_DIR/OVMF_VARS.fd"

ls -lh "$VM_DIR"
