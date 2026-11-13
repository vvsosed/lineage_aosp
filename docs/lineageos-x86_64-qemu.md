# Running LineageOS (AOSP-based) for x86_64 in QEMU

Prepared 2026-11-13.

## What this gives you

An Android virtual machine that boots like a PC (UEFI → GRUB → kernel → Android) on virtio hardware, built from the LineageOS source tree with the `virtio_x86_64` target.

Two things to keep in mind:

- **It is LineageOS, not Google's pure AOSP.** LineageOS is a fork of AOSP. Section 10 describes how to get closer to a plain-AOSP flavour.
- **You have to build it.** LineageOS's build servers do not build the `virtio_*` targets, there are no prebuilt images, and there are no OTA updates. The targets are maintained by individual LineageOS maintainers and are not officially supported.

The flow is: build → installer ISO → QEMU VM → install through Recovery → boot → adb.

## 0. Prerequisites

| Item | Requirement |
|---|---|
| Host | x86_64 Linux with KVM (`/dev/kvm` present) |
| CPU | SSE 4.2; also AVX for LineageOS 22.1 and older |
| RAM for the build | 32 GB or more |
| Disk for the build | 300 GB (more with ccache) |
| Build OS | Ubuntu is what the wiki targets |
| VM resources | 4 GB RAM, 13 GiB system disk, 2 GiB or more for userdata |

## 1. Build environment

On Manjaro, build inside an Ubuntu container and run QEMU natively on the host. Distrobox shares your home directory with the container, so the build output is visible on the host.

```bash
# on the host
sudo pacman -S distrobox podman
distrobox create -n lineage -i ubuntu:22.04
distrobox enter lineage
```

Inside the container:

```bash
sudo apt update
sudo apt install bc bison build-essential ccache curl flex g++-multilib gcc-multilib git git-lfs \
  gnupg gperf imagemagick lib32readline-dev lib32z1-dev libelf-dev liblz4-tool libsdl1.2-dev \
  libssl-dev libxml2 libxml2-utils lzop pngcrush rsync schedtool squashfs-tools xsltproc zip \
  zlib1g-dev python-is-python3 \
  meson glslang-tools python3-mako
```

The last line (`meson glslang-tools python3-mako`) is needed from LineageOS 22.0 on, because the virtio targets build Mesa from upstream.

Install the `repo` tool and set up git:

```bash
mkdir -p ~/bin
curl https://storage.googleapis.com/git-repo-downloads/repo > ~/bin/repo
chmod a+x ~/bin/repo
export PATH="$HOME/bin:$PATH"

git config --global user.email "you@example.com"
git config --global user.name "Your Name"
git lfs install
```

Optional, speeds up rebuilds:

```bash
export USE_CCACHE=1
export CCACHE_EXEC=/usr/bin/ccache
ccache -M 50G
```

## 2. Get the source

```bash
mkdir -p ~/android/lineage && cd ~/android/lineage
repo init -u https://github.com/LineageOS/android.git -b lineage-22.2 --git-lfs --no-clone-bundle
repo sync
```

**Which branch:** the wiki's supported list is `lineage-21.0`, `lineage-22.0`, `lineage-22.1` and `lineage-22.2`, but its own `repo init` example already uses `lineage-23.0`. Start with `lineage-22.2` (Android 15), and try `lineage-23.0` (Android 16) once the setup works.

## 3. Build

```bash
cd ~/android/lineage
source build/envsetup.sh
breakfast virtio_x86_64
m espimage-install      # bootable installer .img
m isoimage-install      # the same as an .iso (x86_64 only)
```

Output, in `out/target/product/virtio_x86_64/`:

- `lineage-*-UNOFFICIAL-virtio_x86_64.img`
- `lineage-*-UNOFFICIAL-virtio_x86_64.iso`

Options:

- **Smaller system disk:** run `export AB_OTA_UPDATER=false` before `breakfast` for a non-A/B layout. The system disk then needs 5 GiB instead of 13 GiB.
- **Other variants:** `virtio_x86_64_car` (Automotive), `virtio_x86_64_tv` (Android TV), `virtio_x86_64_go` (Android Go).

## 4. Prepare the VM files

On the host:

```bash
sudo pacman -S qemu-desktop edk2-ovmf android-tools

mkdir -p ~/vm/lineage && cd ~/vm/lineage
qemu-img create -f qcow2 system.qcow2 13G
qemu-img create -f qcow2 userdata.qcow2 8G
cp /usr/share/edk2/x64/OVMF_VARS.4m.fd OVMF_VARS.fd
ln -s ~/android/lineage/out/target/product/virtio_x86_64/lineage-*-UNOFFICIAL-virtio_x86_64.iso install.iso
```

On Ubuntu the firmware files are `/usr/share/OVMF/OVMF_CODE_4M.fd` and `/usr/share/OVMF/OVMF_VARS_4M.fd`.

## 5. Start the VM

> This command is a translation of the wiki's virt-manager settings into plain QEMU. It has not been run, so expect to adjust it. The wiki's own route is virt-manager.

```bash
qemu-system-x86_64 \
  -machine q35,accel=kvm,memory-backend=mem -cpu host -smp 4 -m 4G \
  -object memory-backend-memfd,id=mem,size=4G,share=on \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd \
  -drive if=pflash,format=raw,file=OVMF_VARS.fd \
  -drive if=virtio,format=qcow2,file=system.qcow2 \
  -drive if=virtio,format=qcow2,file=userdata.qcow2 \
  -cdrom install.iso \
  -device virtio-vga -display gtk \
  -device qemu-xhci -device usb-tablet -device usb-kbd \
  -netdev user,id=n0,hostfwd=tcp::5555-:5555 -device virtio-net-pci,netdev=n0 \
  -audiodev pa,id=a0 -device AC97,audiodev=a0 \
  -serial mon:stdio
```

What each part maps to in the wiki's recipe:

| QEMU option | Wiki setting |
|---|---|
| `-machine q35` | Chipset Q35 |
| the two `pflash` drives | UEFI firmware (OVMF) |
| `memory-backend-memfd ... share=on` | "Enable shared memory" |
| first `if=virtio` drive | Main disk, 13 GiB for A/B |
| second `if=virtio` drive | Userdata disk, 2 GiB or more |
| `-cdrom` | Installer ISO as a SATA CD-ROM |
| `-device virtio-vga` | Video model Virtio |
| `usb-tablet`, `usb-kbd` | Tablet input; keyboard must be USB or PS/2, not VirtIO |
| `-device AC97` | Sound: AC97 |
| `-serial mon:stdio` | Serial console 1: GRUB menu and kernel messages |

For GPU acceleration, replace the video line with:

```bash
  -device virtio-vga-gl -display gtk,gl=on \
```

## 6. Install

1. The VM starts in the installer's boot menu. Choose **Install LineageOS**.
2. In LineageOS Recovery: **Factory reset → Format data/factory reset → Format data**.
3. **Apply update → Choose INSTALL**, and select the `lineage-*-UNOFFICIAL-virtio_x86_64.zip` it offers.
4. **Reboot system now**.

Then stop the VM and remove the `-cdrom install.iso` line from the command.

## 7. First boot

At the boot menu, the first entry boots LineageOS with Mesa graphics. If you run without 3D acceleration and get a black screen, choose **Advanced options → LineageOS (...) (Swiftshader graphics)** for software rendering.

## 8. Connect

- **adb over the network:** the guest accepts adb over its virtual Ethernet. With the port forward in the command above:

  ```bash
  adb connect localhost:5555
  adb shell
  ```

- **adb over VSOCK (alternative):** add `-device vhost-vsock-pci,guest-cid=3` to the QEMU command, then `adb connect vsock:3:5555`.
- **Serial console:** GRUB and kernel messages appear in the terminal where QEMU runs.
- **Fastboot:** in Recovery, **Advanced → Enter fastboot**, then `fastboot -s tcp:<VM IPv4 shown in the menu header> <command>`.

## 9. Updating after a rebuild

There are no OTA updates. After changing the source, rebuild and install the new build manually. The wiki notes that ADB sideload works over Ethernet or VSOCK since 22.1. The exact update procedure was not checked for this guide.

## 10. Getting a plain-AOSP flavour (optional)

`breakfast virtio_x86_64` selects the `lineage_virtio_x86_64` product: AOSP plus LineageOS's additions from `vendor/lineage`. An `aosp_*` product for the same device would build the stock AOSP package set without those additions.

Whether the virtio device tree ships such a product was not confirmed for this guide. Check after the sync:

```bash
cd ~/android/lineage
grep -r "PRODUCT_NAME" device/virt/*/*.mk
```

- **If `aosp_virtio_x86_64` exists:** select it with `lunch` instead of `breakfast`. Run `lunch` with no arguments to list the valid target strings.
- **If it does not:** add one. LineageOS's real-PC tree has a model for this, `aosp_basic_x86_64_pc.mk`. A sketch for the virtio device (adjust the paths to what you find in `device/virt/`):

  ```make
  # device/virt/<dir>/aosp_virtio_x86_64.mk
  $(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit_only.mk)
  $(call inherit-product, $(SRC_TARGET_DIR)/product/full_base.mk)
  $(call inherit-product, device/virt/<dir>/device.mk)

  PRODUCT_NAME := aosp_virtio_x86_64
  PRODUCT_DEVICE := virtio_x86_64
  PRODUCT_BRAND := Android
  PRODUCT_MODEL := AOSP on virtio x86_64
  ```

  Then add the file to `PRODUCT_MAKEFILES` in that directory's `AndroidProducts.mk`.

Limits of this approach:

- The platform source in a LineageOS checkout (`frameworks/base` and the rest) is still LineageOS's fork. The result is LineageOS code without the LineageOS extras, not Google's pure AOSP.
- The device's `device.mk` and the image-building targets may assume LineageOS pieces. Expect to fix build errors.
- For pure AOSP you would move the device tree into a checkout of Google's AOSP manifest and bring along or replace the LineageOS-only dependencies (for example `device/virt/virt-common` and the GRUB prebuilts in `prebuilts/bootmgr`). That is real porting work.

## 11. Known issues and troubleshooting

| Symptom | What to check |
|---|---|
| Wrong display colours | Known issue with SwiftShader graphics |
| Video playback broken | Known issue with Mesa graphics |
| Black screen after boot | Use the SwiftShader boot entry, or enable `virtio-vga-gl` |
| QEMU refuses to start with KVM | `/dev/kvm` missing; enable virtualization in firmware, add your user to the `kvm` group |
| Firmware file not found | OVMF paths differ per distro; see section 4 |
| Keyboard does not work | Use a USB or PS/2 keyboard device, not VirtIO |
| `adb connect` fails | Confirm the VM has network, and check Developer options for ADB settings |
| VM does not boot on an older CPU | SSE 4.2 is required (AVX too for 22.1 and older) |

## What is verified and what is not

**Taken from the LineageOS wiki:** targets, supported branches, package list, build commands, output files, VM settings, installation steps, adb and console access, known issues.

**Adapted for this guide and not tested:**

- the plain-QEMU command line in section 5
- the Manjaro package names and firmware paths
- the distrobox build setup
- the `aosp_virtio_x86_64.mk` sketch in section 10

## Sources

- LineageOS wiki, "Building and installing for libvirt QEMU virtual machine": https://wiki.lineageos.org/libvirt-qemu
- Newer mirror of the same page: https://lineage-wiki.mainlining.org/libvirt-qemu.html
- LineageOS basic x86_64 PC device tree: https://github.com/LineageOS/android_device_pc_basic_x86_64_pc
- `aosp_basic_x86_64_pc.mk`: https://github.com/LineageOS/android_device_pc_basic_x86_64_pc/blob/lineage-24.0/aosp_basic_x86_64_pc.mk
