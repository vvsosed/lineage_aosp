# Android 17 (AOSP product) from the LineageOS tree in QEMU: the procedure that worked

Built and booted on 2026-11-14. This replaces the investigation written on 2026-11-13, which followed the LineageOS wiki (installer ISO, Recovery, virt-manager) and was never run in that form.

`README.md` is the short guide to the scripts. This document records what the scripts do, why, what went wrong on the way, and what was measured, so the result can be reproduced or changed without rediscovering it.

## Result

| | |
|---|---|
| Android | 17 (SDK 37), build ID `CP2A.260605.016`, `userdebug` |
| Product | `aosp_vm_x86_64` (this project), device `virtio_x86_64` (LineageOS) |
| Source | LineageOS `lineage-24.0`, synced 2026-11-14, 1,239 repositories, shallow |
| Kernel | 6.18.32, built from `kernel/virt/virtio` (`gki_defconfig` plus the device's fragments), 112 modules |
| Graphics | Mesa 26.2.3 in the guest, virgl on the host's GPU (Radeon RX 5700 XT), 1280x800 |
| Boot | UEFI (OVMF) → GRUB → kernel → Android; first boot 3.5 minutes, later boots 25-35 seconds |
| Checked | lock screen, launcher, Settings, network (ping), adb, clean shutdown |

Host: Manjaro Linux, 24 threads, 64 GB RAM, QEMU 11.1.2, Docker. Nothing needed `sudo`.

## How this differs from the LineageOS wiki

| Wiki | Here | Why |
|---|---|---|
| `lineage_virtio_x86_64` product | `aosp_vm_x86_64`, a wrapper around the tree's `aosp_virtio_x86_64` | The goal was an AOSP flavour: no LineageOS apps, branding or updater |
| Build on Ubuntu | Ubuntu 24.04 in a Docker container, source and output bind-mounted | The host is Manjaro |
| `m espimage-install` or `isoimage-install`, then install through Recovery | `m diskimage-vda`: a complete 13 GiB disk image with GRUB and both A/B slots | No installation step; the ISO targets exist only for LineageOS products |
| virt-manager / libvirt | Plain `qemu-system-x86_64` | One script, no daemon |
| Kernel built inline | Kernel built first with the LineageOS product, then used as a prebuilt | Only `lineage_*` products can build the kernel |

## The procedure

Each step names the script that does it and the commands underneath.

### 1. Build environment: `scripts/image-build.sh`

An Ubuntu 24.04 image (`docker/Dockerfile`) with the wiki's package list, plus `meson glslang-tools python3-mako python3-ply python3-yaml` for Mesa, `erofs-utils`, `kmod`, `cpio`, `zstd`, `xxd` for the kernel and images, and the `repo` tool. The container user has the host user's UID, so files on the bind mounts belong to the host user.

`scripts/container.sh` runs a command in it. It mounts the source directory, the work directory and this project at the same paths as on the host, and mounts the output directory (NVMe) over `out` in the source tree (HDD).

### 2. Source: `scripts/sync.sh`

```bash
repo init -u https://github.com/LineageOS/android.git -b lineage-24.0 --git-lfs --no-clone-bundle --depth=1
repo sync -c -j8 --no-tags --no-clone-bundle
```

`.repo` is 35 GB. `--depth=1` matters: without it the prebuilt toolchains alone are hundreds of GB. See "An interrupted sync" below for the trap in it.

### 3. Kernel: `scripts/build-kernel.sh`

```bash
source build/envsetup.sh
breakfast virtio_x86_64            # LineageOS product; fetches the device trees and the kernel source
m prebuilt-kernel-repo
rsync -a --delete out/target/product/virtio_x86_64/kernel-virtio/6.18/x86_64/ \
                  device/virt/kernel-virtio/6.18/x86_64/
```

12 minutes of building (13 with the setup). The result is `kernel` (a 28 MB bzImage), 112 `.ko` files and `.kernel_version.txt`.

### 4. Android: `scripts/build-aosp.sh`

```bash
mv kernel/virt/virtio/Makefile kernel/virt/virtio/Makefile.parked   # makes the device use the prebuilt
source build/envsetup.sh
source vendor/lineage/vars/aosp_target_release                     # aosp_target_release=cp2a
export TARGET_PRODUCT=aosp_vm_x86_64 TARGET_RELEASE=$aosp_target_release TARGET_BUILD_VARIANT=userdebug
export LINEAGE_BUILD=
m -j8 diskimage-vda
```

Before that, the script puts this project's parts into the tree (`scripts/env.sh`): every device folder `device/*/*` (the tablet's only for the tablet's own builds), microG and Google Maps into `device/shared/apps/google` when their APK files are in `~/aosp/apps`, and the patches under `patches/`. `OUT_DIR` must be unset.

Output: `out/target/product/virtio_x86_64/disk-vda.img`, 13 GiB (EFI, a 12 GiB `super` with both slots, boot, vendor_boot, persist and so on). 171,409 build steps.

### 5. VM disks: `scripts/vm-create.sh`

```bash
qemu-img convert -O qcow2 disk-vda.img ~/aosp/vm/vda.qcow2     # 2.0 GB as qcow2
qemu-img create -f qcow2 ~/aosp/vm/vdb.qcow2 16G               # userdata; Android formats the whole disk
cp /usr/share/edk2/x64/OVMF_VARS.4m.fd ~/aosp/vm/OVMF_VARS.fd
```

### 6. Run: `scripts/vm-run.sh`

```bash
qemu-system-x86_64 \
  -machine q35,accel=kvm -cpu host -smp 6 -m 6G \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd \
  -drive if=pflash,format=raw,file=OVMF_VARS.fd \
  -device qemu-xhci,id=xhci,addr=04.0 -device usb-kbd,bus=xhci.0 -device usb-tablet,bus=xhci.0 \
  -drive if=none,id=vda,format=qcow2,discard=unmap,file=vda.qcow2 \
  -device virtio-blk-pci,drive=vda,bootindex=0,addr=05.0 \
  -drive if=none,id=vdb,format=qcow2,discard=unmap,file=vdb.qcow2 \
  -device virtio-blk-pci,drive=vdb,addr=06.0 \
  -device virtio-vga-gl,xres=1280,yres=800,addr=01.0 -display sdl,gl=on \
  -netdev user,id=n0,hostfwd=tcp:127.0.0.1:5555-:5555,hostfwd=tcp:127.0.0.1:5554-:5554 \
  -device virtio-net-pci,netdev=n0,addr=07.0 \
  -device virtio-rng-pci,addr=08.0 \
  -audiodev pipewire,id=a0 -device AC97,audiodev=a0,addr=09.0 \
  -device virtio-serial-pci,addr=0a.0 \
  -chardev socket,id=con0,path=console.sock,server=on,wait=off -device virtconsole,chardev=con0 \
  -chardev file,id=con1,path=logcat.log -device virtconsole,chardev=con1 \
  -qmp unix:qmp.sock,server=on,wait=off \
  -serial mon:stdio
```

The parts that are not obvious:

- **`addr=01.0` on the GPU, and fixed addresses everywhere else.** See "The GPU's PCI address" below. This is the one setting that decides between a working screen and a black one.
- **`-display sdl` with `xres`/`yres`.** See "Screen size" below.
- **The system disk must be the first virtio disk (`vda`) and userdata the second (`vdb`).** The boot configuration has `androidboot.partition_map=vdb,userdata`.
- **Keyboard and pointer are USB devices.** The wiki says VirtIO input does not work.
- **The two virtio consoles** are Android's shell console (`androidboot.console=hvc0`) and its crash log (`androidboot.seriallogging=hvc1`).

Then:

```bash
adb connect localhost:5555
adb shell getprop sys.boot_completed      # 1 when booted
adb exec-out screencap -p > shot.png
adb shell reboot -p                       # shuts down; QEMU exits with status 0
```

## What an AOSP product needs in the LineageOS tree

The tree contains an `aosp_virtio_x86_64` product, but only `lineage_*` products are kept working. It failed in five places. The fixes are in `device/shared/products/aosp_in_lineage_tree.mk`, which the wrapper product `aosp_vm_x86_64` inherits before the upstream product, and in how `scripts/env.sh` hides the kernel source.

| # | Where and when | Message | Cause | Fix |
|---|---|---|---|---|
| 1 | Soong, 1 minute | `module "prebuilt_libprotobuf-cpp-full-21.12-vendorcompat" already defined` | `hardware/lineage/compat` and `prebuilts/misc/protobuf_vendorcompat` define the same modules; LineageOS products exclude the second | `PRODUCT_SOURCE_ROOT_DIRS += -prebuilts/misc/protobuf_vendorcompat` (and `-kernel/platform`) |
| 2 | Soong, 2 minutes | `vendor/lineage/build/soong/Android.bp ... unknown variable '$(KERNEL_BUILD_OUT_PREFIX)'` | The kernel-header generator modules expect Soong variables that are exported only when `LINEAGE_BUILD` is set | Define the `lineageVarsPlugin` variables, empty |
| 3 | Kati, 3 minutes | `Missing compilation artifacts ... org.lineageos.platform.odex` | `build/make/target/product/media_system.mk` lists `org.lineageos.platform` as a system server jar for every product | Add `org.lineageos.platform`, `org.lineageos.platform-res`, `LineageSettingsProvider` |
| 4 | Ninja, at 86% | `rev-parse: [Errno 2] No such file or directory: '.../kernel/virt/virtio'` in the `build-manifest.xml` step | `vendor/lineage/build/tasks/build-manifest_xml.mk` runs `repo manifest -r`, which needs the directory of every repository; an earlier version of the script moved the kernel source out of the tree | Keep the directory, rename only its `Makefile` |
| 5 | Kati, 1 minute | `vendor/lineage/build/tasks/kernel.mk:812: error: overriding commands for target '.../kernel'` | With the directory present, LineageOS's kernel makefile sets up an inline kernel build that collides with the prebuilt | `TARGET_NO_KERNEL_OVERRIDE := true`, as LineageOS's GSI and Cuttlefish products do |

### What the result is, and is not

- The package set and product configuration are AOSP's (`full_base.mk`): AOSP launcher, no LineageOS apps, no updater, no LineageOS branding or overlays.
- The platform repositories are LineageOS's forks. `frameworks/base` loads resources from `org.lineageos.platform` and reads LineageSettings, so that library and its settings provider are in the image. They are the only two LineageOS packages (`pm list packages | grep lineage`).
- LineageOS's own system services are not started. Their feature declarations are left out on purpose, because their SELinux rules (`device/lineage/sepolicy`) are included only when `LINEAGE_BUILD` is set. The framework and SystemUI look two of them up anyway (`lineagehardware`, `lineageglobalactions`), which shows as SELinux `find` denials in the log and has no visible effect.
- Settings is LineageOS's fork and shows "LineageOS version: Unknown".
- `adb root` does nothing: LineageOS's `adbd` asks `adbroot_service`, which this product lacks. `adb shell su 0 COMMAND` works. adb needs no authorization.
- Pure Google AOSP would mean moving the device trees to a checkout of Google's manifest and replacing the LineageOS-only dependencies. That was not attempted.

## Problems on the way, and what they teach

### An interrupted sync turns into a full-history download

`repo` (v2.73) keeps `--depth=1` only for repositories that are new or already shallow. An interrupted attempt leaves empty repository directories behind, and the next attempt fetches those with their whole history. After a network outage the second attempt was downloading hundreds of GB. `sync.sh` now runs `scripts/reset-unfetched.py --apply` before every attempt; it removes never-finished repositories so they count as new. To check a running sync: `docker top aosp-sync -eo args | grep 'git fetch'` should show `--depth=1`.

### `OUT_DIR` must not be set

Android 17 builds with siso, which finds its configuration relative to the source tree. With an absolute `OUT_DIR` the build stops after about five minutes with `failed to load @config//main.star: open main.star: no such file or directory`. The output directory is therefore the default `out`, and the NVMe directory is bind-mounted over it.

### Memory

At the default parallelism (26 jobs on 24 threads) the build ran for 2 h 18 min, reached 79%, and ran out of memory: about a dozen JVMs with 4 GB heaps (R8, kotlinc) next to siso's own 17 GB, a load average above 200, and the kernel's OOM killer. With `BUILD_JOBS=8` it used far less (25-29 GB stayed free) and the remaining 21% took an hour. Stopped builds resume where they were.

### The GPU's PCI address

The first boot reached `sys.boot_completed=1` with a black 640x480 screen. SystemUI and Launcher3 were crashing in a loop with `SIGSEGV` in a thread named `llvmpipe-N`: the whole system was rendering in software, although the kernel reported `virtio_gpu` with `+virgl`.

The cause is in the guest's SELinux policy. `device/virt/virtio-common/sepolicy/vendor/genfs_contexts` labels the GPU's sysfs directory by PCI address: `0000:00:01.0` for "libvirt-qemu x86_64", plus `00:02.0` and `00:03.0` for other hypervisors. Mesa identifies the GPU by reading `/sys/dev/char/226:128/device/uevent`. QEMU had placed the GPU at `00:04.0` (after the USB controller and the two disks), so the file had the generic `sysfs` label, every graphics process was denied reading it, and Mesa fell back to llvmpipe without a message. The USB controller sat at `00:01.0` and the disks at `00:02.0` and `00:03.0`, labelled as GPUs.

How it was found: `dumpsys SurfaceFlinger | grep GLES:` named llvmpipe; a root shell (permissive domain) running `bootanimation` got virgl; the kernel log on the serial console had hundreds of `avc: denied { read } ... name="uevent" ... tcontext=u:object_r:sysfs:s0` lines. The logcat buffer had already been overwritten by the crash loop, so the kernel log was the only place that still showed them.

With the GPU at `00:01.0` the renderer is `virgl (AMD Radeon RX 5700 XT ...)` and the crashes are gone.

### Screen size

QEMU's GTK window tells the guest to prefer a screen mode of the window's size. While the guest kernel takes over the display, QEMU shows a 640x480 placeholder, the window shrinks to it, and Android boots at 640x480. The SDL window reports only resizes made by the user, so the GPU device's `xres`/`yres` properties hold. `vm-run.sh` therefore uses SDL by default with `VM_RES` (1280x800). With GTK, the size can be set in GRUB under Settings → Display resolution, which adds `virtio_gpu.force_resolution=` to the kernel command line and is remembered on the `persist` partition.

### Smaller ones

- **Unix socket paths are limited to 107 characters.** The VM directory must have a short path.
- **`-display egl-headless` with GPU acceleration segfaults inside the host's Mesa when QEMU exits** (seen in the dry run before Android existed). The windowed modes exit cleanly.
- **QMP `screendump` returns `no surface`** once the guest draws through the GPU. It works in the firmware and in GRUB.
- **The ACPI power button** (`system_powerdown`) is a short press for Android: the screen turns off.
- **SurfaceFlinger aborts once per boot** with "couldn't find an OpenGL ES implementation": it starts before the device's GPU detection (`virtgpu_detect`) has set `ro.hardware.egl`. init restarts it.
- **`/usr/bin/qemu-img: No such file or directory`** in the build log comes from the device's UTM template task and is harmless.

## Measured

| Step | Time | Notes |
|---|---|---|
| Container image | a few minutes | |
| Source sync | hours at 4-5 MiB/s | Three attempts over two days; the last one, after the repair, ran 43 minutes |
| Kernel stage | 13 minutes | |
| Android build | about 3 h 20 min | 2 h 18 min (default parallelism, to 79%), 50 min and 10 min (`BUILD_JOBS=8`) |
| VM disk creation | 6 seconds | |
| First boot | 3.5 minutes | Formats userdata, unpacks the compressed system modules (APEX files) |
| Later boots | 25-35 seconds | |

| Directory | Size |
|---|---|
| `.repo` in the source tree | 35 GB |
| Build output (`~/aosp/out`) | 133 GB |
| ccache | 9 GB |
| VM (`vda.qcow2`, `vdb.qcow2` after a few boots) | 3 GB |

## Not tested

- `--no-gl` and `--headless` with the built image, and the software-rendering GRUB entries
- Recovery, fastbootd, the second A/B slot, updating after a rebuild
- Sound, video playback, camera, Bluetooth and Wi-Fi emulation inside Android
- `lunch` instead of the environment variables for selecting the AOSP product
- The LineageOS product (`PRODUCT_PREFIX=lineage`), which was the fallback and was not needed

## Sources

- LineageOS wiki, "Building and installing for libvirt QEMU virtual machine": https://wiki.lineageos.org/libvirt-qemu
- Device trees (branch `lineage-24.0`): https://github.com/LineageOS/android_device_virt_virtio_x86_64, https://github.com/LineageOS/android_device_virt_virtio-common, https://github.com/LineageOS/android_device_virt_virt-common, https://github.com/LineageOS/android_device_mainline_common
- Community QEMU launcher for the same disk images: https://github.com/jqssun/android-lineage-qemu
- Files in the source tree that explain the behaviour described above: `vendor/lineage/build/envsetup.sh`, `vendor/lineage/build/tasks/kernel.mk`, `vendor/lineage/build/tasks/build-manifest_xml.mk`, `device/virt/virt-common/build/tasks/01-diskimage.mk`, `device/virt/virtio-common/sepolicy/vendor/genfs_contexts`, `device/virt/virt-common/bootmgr/grub/grub-boot.cfg`
