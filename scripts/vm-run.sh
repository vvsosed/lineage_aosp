#!/usr/bin/env bash
# Start the Android VM in QEMU. Runs on the host.
#
#   scripts/vm-run.sh [options] [-- extra QEMU arguments]
#
#   --gtk          GTK window instead of SDL. It has QEMU's menu bar, but it tells the guest
#                  to use the window's size as the screen size, and the window is 640x480
#                  at the moment Android starts. With it, set a size in GRUB:
#                  Settings -> Display resolution. (--sdl is the default and is accepted.)
#   --no-gl        no GPU acceleration; then pick a software-rendering entry in GRUB:
#                  Advanced options -> "... (Mesa swrast graphics)" or "(Swiftshader graphics)"
#   --headless     no window (rendering still happens; to look, use
#                  adb exec-out screencap -p > shot.png).
#                  Known issue on this host (QEMU 11.1.2, Mesa 26.2.4): with GPU acceleration
#                  QEMU segfaults in Mesa while exiting. Shut the guest down first
#                  (adb shell reboot -p), or combine with --no-gl.
#   --serial-log   write the serial console to $VM_DIR/serial.log instead of this terminal
#   --card FILE    notebook test: boot FILE (a card image made by scripts/card-write.sh
#                  IMAGE FILE --size 29G) from an emulated USB card reader. The VM disks
#                  are not attached. In GRUB choose the first entry within 10 seconds,
#                  because the image's default entry is for the notebook's Intel GPU.
#   --sata         with --card: attach FILE as an internal SATA disk instead (as an SSD in
#                  the notebook's M.2 slot); the VM then also says that it is that notebook,
#                  whose internal disks Android mounts. A second SATA disk, to stand for the
#                  notebook's hard disk, goes behind "--":
#                  -- -drive if=none,id=hdd,format=raw,file=F -device ide-hd,bus=ide.1,drive=hdd
#   --nvme         with --card: attach FILE as an internal NVMe disk instead (as in an Intel NUC;
#                  internal SATA disks are then another system's, and left alone)
#   --net MODEL    network card: virtio (default), or e1000e or igb, Intel's of the NUCs (QEMU
#                  has no I225/I226)
#
# Environment: VM_CPUS (default 6), VM_MEM (default 6G),
#              VM_RES (default 1280x800): Android's screen size, WIDTHxHEIGHT
#              AOSP_DEVICE=virtio_x86_64_car: the Android Automotive VM (disks in ~/aosp/vm-car).
#              Only one VM can run at a time: both use ports 5554 and 5555 on this PC.
#
# While it runs:
#   adb connect localhost:5555        adb (no authorization prompt in this build)
#   adb shell reboot -p               shut Android down; QEMU then exits
#   $VM_DIR/qmp.sock                  QMP control socket
#   $VM_DIR/console.sock              Android shell console (socat - UNIX-CONNECT:...)
#   $VM_DIR/logcat.log                Android logcat
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$here/scripts/env.sh"

display=sdl gl=1 headless=0 serial_log=0 card="" sata=0 nvme=0 net=virtio
while [[ $# -gt 0 ]]; do
    case "$1" in
        --sdl) display=sdl ;;
        --gtk) display=gtk ;;
        --no-gl) gl=0 ;;
        --headless) headless=1 ;;
        --serial-log) serial_log=1 ;;
        --card) [[ $# -ge 2 ]] || die "--card needs an image file"; card="$2"; shift ;;
        --sata) sata=1 ;;
        --nvme) nvme=1 ;;
        --net) [[ $# -ge 2 ]] || die "--net needs a model"; net="$2"; shift ;;
        --) shift; break ;;
        -h|--help) sed -n '2,42p' "${BASH_SOURCE[0]}"; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
    shift
done

(( ! sata && ! nvme )) || [[ -n "$card" ]] || die "--sata and --nvme need --card FILE"
(( ! sata || ! nvme )) || die "--sata or --nvme, not both"
case "$net" in
    virtio) net=virtio-net-pci ;;
    e1000e|igb) ;;
    *) die "--net must be virtio, e1000e or igb, not '$net'" ;;
esac
ovmf_code="${OVMF_CODE:-/usr/share/edk2/x64/OVMF_CODE.4m.fd}"
[[ -f "$ovmf_code" ]] || die "UEFI firmware not found at $ovmf_code (set OVMF_CODE)"
if [[ -n "$card" ]]; then
    [[ -f "$card" ]] || die "no such card image: $card"
    # Own UEFI variable store, so the VM's boot entries stay untouched.
    vars="$VM_DIR/OVMF_VARS.card.fd"
    if [[ ! -f "$vars" ]]; then
        ovmf_vars="${OVMF_VARS:-/usr/share/edk2/x64/OVMF_VARS.4m.fd}"
        [[ -f "$ovmf_vars" ]] || die "OVMF variable store not found at $ovmf_vars (set OVMF_VARS)"
        mkdir -p "$VM_DIR"
        cp "$ovmf_vars" "$vars"
        chmod u+w "$vars"
    fi
    if (( sata )); then
        # The q35 machine's own SATA controller (00:1f.2), first port.
        name="Android (disk image on an internal SATA port)"
        disks=(
            -drive if=none,id=card,format=raw,discard=unmap,file="$card"
            -device ide-hd,bus=ide.0,drive=card,bootindex=0
            -smbios type=1,product=TM1709
        )
    elif (( nvme )); then
        name="Android (disk image on an internal NVMe disk)"
        disks=(
            -drive if=none,id=card,format=raw,discard=unmap,file="$card"
            # In a subsystem, as an SSD that says it can have several controllers: Android's
            # init found no partitions on such a disk with CONFIG_NVME_MULTIPATH (intel_pc.config).
            -device nvme-subsys,id=nvmss
            -device nvme,id=nvme0,subsys=nvmss,serial=vm-nvme,addr=05.0
            -device nvme-ns,bus=nvme0,drive=card,nsid=1,bootindex=0
        )
    else
        name="Android (card image in a USB reader)"
        disks=(
            -drive if=none,id=card,format=raw,file="$card"
            -device usb-storage,bus=xhci.0,drive=card,removable=on,bootindex=0
        )
    fi
else
    vars="$VM_DIR/OVMF_VARS.fd"
    for f in "$vars" "$VM_DIR/vda.qcow2" "$VM_DIR/vdb.qcow2"; do
        [[ -f "$f" ]] || die "missing $f; run scripts/vm-create.sh first"
    done
    name="Android ($AOSP_DEVICE)"
    disks=(
        -drive if=none,id=vda,format=qcow2,discard=unmap,file="$VM_DIR/vda.qcow2"
        -device virtio-blk-pci,drive=vda,bootindex=0,addr=05.0
        -drive if=none,id=vdb,format=qcow2,discard=unmap,file="$VM_DIR/vdb.qcow2"
        -device virtio-blk-pci,drive=vdb,addr=06.0
    )
fi
[[ -r /dev/kvm && -w /dev/kvm ]] || die "/dev/kvm is not accessible"

# Graphics. xres/yres is the screen mode the guest is told to prefer; Android takes it at boot.
res="${VM_RES:-1280x800}"
[[ "$res" =~ ^([0-9]+)x([0-9]+)$ ]] || die "VM_RES must look like 1280x800, got '$res'"
if (( gl )); then gpu=virtio-vga-gl; else gpu=virtio-vga; fi
gpu+=",xres=${BASH_REMATCH[1]},yres=${BASH_REMATCH[2]}"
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

# PCI slots are fixed on purpose. The guest's SELinux policy labels the GPU's sysfs directory
# by PCI address, and for QEMU on x86_64 it expects the GPU at 00:01.0 (where libvirt puts
# it); 00:02.0 and 00:03.0 carry the same label for other hypervisors. With the GPU at any
# other address Android's graphics stack cannot identify it, silently falls back to software
# rendering, and SystemUI and the launcher then crash in a loop (seen on 2026-11-14 with the
# GPU at 00:04.0). So: GPU at 01, nothing at 02 or 03, everything else from 04 up.
# A device added after "--" without addr= gets the lowest free slot, which is 02.

exec qemu-system-x86_64 \
    -name "$name" \
    -machine q35,accel=kvm -cpu host -smp "${VM_CPUS:-6}" -m "${VM_MEM:-6G}" \
    -drive if=pflash,format=raw,readonly=on,file="$ovmf_code" \
    -drive if=pflash,format=raw,file="$vars" \
    -device qemu-xhci,id=xhci,addr=04.0 -device usb-kbd,bus=xhci.0 -device usb-tablet,bus=xhci.0 \
    "${disks[@]}" \
    -device "$gpu",addr=01.0 "${disp[@]}" \
    -netdev user,id=n0,hostfwd=tcp:127.0.0.1:5555-:5555,hostfwd=tcp:127.0.0.1:5554-:5554 \
    -device "$net",netdev=n0,addr=07.0 \
    -device virtio-rng-pci,addr=08.0 \
    "${audio[@]}" -device AC97,audiodev=a0,addr=09.0 \
    -device virtio-serial-pci,addr=0a.0 \
    -chardev socket,id=con0,path="$VM_DIR/console.sock",server=on,wait=off \
    -device virtconsole,chardev=con0 \
    -chardev file,id=con1,path="$VM_DIR/logcat.log" \
    -device virtconsole,chardev=con1 \
    -qmp unix:"$VM_DIR/qmp.sock",server=on,wait=off \
    "${serial[@]}" \
    "$@"
