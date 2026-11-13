#!/usr/bin/env bash
# Start the Android VM in QEMU. Runs on the host.
#
#   scripts/vm-run.sh [options] [-- extra QEMU arguments]
#
#   --sdl          SDL window instead of GTK (still with GPU acceleration)
#   --no-gl        no GPU acceleration; then pick a software-rendering entry in GRUB:
#                  Advanced options -> "... (Mesa swrast graphics)" or "(Swiftshader graphics)"
#   --headless     no window (rendering still happens; use scripts/qmp.py screenshot to look).
#                  Known issue on this host (QEMU 11.1.2, Mesa 26.2.4): with GPU acceleration
#                  QEMU segfaults in Mesa while exiting. Shut the guest down first
#                  (scripts/qmp.py powerdown), or combine with --no-gl.
#   --serial-log   write the serial console to $VM_DIR/serial.log instead of this terminal
#
# Environment: VM_CPUS (default 6), VM_MEM (default 6G)
#
# While it runs:
#   adb connect localhost:5555        adb (userdebug: allow the prompt in the VM window)
#   $VM_DIR/qmp.sock                  QMP control socket
#   $VM_DIR/console.sock              Android shell console (socat - UNIX-CONNECT:...)
#   $VM_DIR/logcat.log                Android logcat
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$here/scripts/env.sh"

display=gtk gl=1 headless=0 serial_log=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --sdl) display=sdl ;;
        --no-gl) gl=0 ;;
        --headless) headless=1 ;;
        --serial-log) serial_log=1 ;;
        --) shift; break ;;
        -h|--help) sed -n '2,20p' "${BASH_SOURCE[0]}"; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
    shift
done

ovmf_code="${OVMF_CODE:-/usr/share/edk2/x64/OVMF_CODE.4m.fd}"
for f in "$ovmf_code" "$VM_DIR/OVMF_VARS.fd" "$VM_DIR/vda.qcow2" "$VM_DIR/vdb.qcow2"; do
    [[ -f "$f" ]] || die "missing $f; run scripts/vm-create.sh first"
done
[[ -r /dev/kvm && -w /dev/kvm ]] || die "/dev/kvm is not accessible"

# Graphics
if (( gl )); then gpu=virtio-vga-gl; else gpu=virtio-vga; fi
if (( headless )); then
    if (( gl )); then disp=(-display egl-headless); else disp=(-display none); fi
    audio=(-audiodev none,id=a0)
else
    if (( gl )); then disp=(-display "$display,gl=on"); else disp=(-display "$display"); fi
    audio=(-audiodev pipewire,id=a0)
fi

# Serial console: GRUB menu text and kernel messages
if (( serial_log )); then serial=(-serial "file:$VM_DIR/serial.log"); else serial=(-serial mon:stdio); fi

rm -f "$VM_DIR/qmp.sock" "$VM_DIR/console.sock"

exec qemu-system-x86_64 \
    -name "Android (virtio x86_64)" \
    -machine q35,accel=kvm -cpu host -smp "${VM_CPUS:-6}" -m "${VM_MEM:-6G}" \
    -drive if=pflash,format=raw,readonly=on,file="$ovmf_code" \
    -drive if=pflash,format=raw,file="$VM_DIR/OVMF_VARS.fd" \
    -drive if=none,id=vda,format=qcow2,discard=unmap,file="$VM_DIR/vda.qcow2" \
    -device virtio-blk-pci,drive=vda,bootindex=0 \
    -drive if=none,id=vdb,format=qcow2,discard=unmap,file="$VM_DIR/vdb.qcow2" \
    -device virtio-blk-pci,drive=vdb \
    -device "$gpu" "${disp[@]}" \
    -device qemu-xhci,id=xhci -device usb-kbd,bus=xhci.0 -device usb-tablet,bus=xhci.0 \
    -netdev user,id=n0,hostfwd=tcp:127.0.0.1:5555-:5555,hostfwd=tcp:127.0.0.1:5554-:5554 \
    -device virtio-net-pci,netdev=n0 \
    -device virtio-rng-pci \
    "${audio[@]}" -device AC97,audiodev=a0 \
    -device virtio-serial-pci \
    -chardev socket,id=con0,path="$VM_DIR/console.sock",server=on,wait=off \
    -device virtconsole,chardev=con0 \
    -chardev file,id=con1,path="$VM_DIR/logcat.log" \
    -device virtconsole,chardev=con1 \
    -qmp unix:"$VM_DIR/qmp.sock",server=on,wait=off \
    "${serial[@]}" \
    "$@"
