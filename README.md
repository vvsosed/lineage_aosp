# Android 17 (AOSP product) in QEMU

Scripts to build an AOSP-flavoured Android 17 from the LineageOS source tree and run it in stock QEMU as a PC-style VM (UEFI → GRUB → kernel → Android) on virtio hardware.

- **Product:** `aosp_virtio_x86_64`, from LineageOS's `virtio_x86_64` device tree on branch `lineage-24.0`.
- **What "AOSP" means here:** the apps and product configuration are stock AOSP, with no LineageOS additions. The platform repositories are still LineageOS's forks of AOSP.
- **No prebuilt images exist.** You build it; expect a download of tens of GB and a build of several hours.

## Status (2026-11-13)

| Step | State on this machine |
|---|---|
| Build container image | Done and checked |
| QEMU launcher | Dry-run with empty disks: firmware starts, screenshot and clean exit work |
| Source sync | Running |
| Kernel stage | Not run yet |
| Android build | Not run yet |
| VM boot, adb | Not run yet |

The build and boot steps below are therefore untested so far. This table is updated as steps complete.

## Requirements

- x86_64 Linux host with KVM (`/dev/kvm`), a CPU with SSE 4.2
- Docker (your user in the `docker` group), QEMU, OVMF (`edk2-ovmf`), `adb`
- 64 GB RAM recommended by the LineageOS wiki
- Disk: roughly 150-200 GB for the source and 150-200 GB for build output

Nothing needs `sudo` if those are in place.

## Layout

Paths are set in `scripts/env.sh` and can be overridden from the environment.

| What | Default path |
|---|---|
| Source tree | `/media/SosedData2/aosp/lineage-24.0` |
| Build output (`OUT_DIR`) | `~/aosp/out` |
| ccache (30 GB cap) | `~/aosp/ccache` |
| Container home | `~/aosp/home` |
| Logs of detached steps | `~/aosp/logs` |
| VM disks | `~/aosp/vm` |

## Steps

Run from this directory. The long steps run in detached containers, so they survive a closed terminal.

```bash
# 1. Build environment (Ubuntu 24.04 image, a few minutes)
scripts/image-build.sh

# 2. Source sync (hours; resumes if re-run)
scripts/container.sh -d aosp-sync scripts/sync.sh

# 3. Kernel, built with the LineageOS product
scripts/container.sh -d aosp-kernel scripts/build-kernel.sh

# 4. Android, built with the AOSP product -> disk-vda.img
scripts/container.sh -d aosp-build scripts/build-aosp.sh

# 5. Create the VM disks from the image
scripts/vm-create.sh

# 6. Start the VM
scripts/vm-run.sh
```

Watching a detached step:

```bash
docker inspect -f '{{.State.Status}} exit={{.State.ExitCode}}' aosp-build
tail -f ~/aosp/logs/aosp-build.log
```

`repo sync` prints progress only to a terminal, so the sync log stays nearly empty; watch `du -sh /media/SosedData2/aosp/lineage-24.0/.repo` instead.

### Why the build has two stages

Only `lineage_*` products can build the kernel inline. The AOSP product takes a prebuilt kernel from `device/virt/kernel-virtio/`, and no public prebuilt exists. So:

1. `build-kernel.sh` selects the LineageOS product, runs `m prebuilt-kernel-repo`, and copies the result into `device/virt/kernel-virtio/`.
2. `build-aosp.sh` moves the kernel source out of the tree (to `/media/SosedData2/aosp/kernel-virt-virtio.src`) so the prebuilt is used, selects `aosp_virtio_x86_64` through environment variables, and runs `m diskimage-vda`.

The product is selected with environment variables instead of `lunch`, because LineageOS's `lunch` would download the kernel source again.

### If the AOSP product will not build

Build the LineageOS product instead. It is the one the LineageOS wiki documents:

```bash
PRODUCT_PREFIX=lineage scripts/container.sh -d aosp-build scripts/build-aosp.sh
```

Other switches, set on the host before `container.sh`:

| Variable | Effect |
|---|---|
| `BUILD_JOBS=12` | Limit build parallelism (use if the build runs out of memory) |
| `SYNC_JOBS=4` | Sync parallelism (default 8) |
| `TARGET_NO_KERNEL_OVERRIDE=true` | Skip LineageOS's kernel makefile, if it stops with `NO KERNEL` |

## Using the VM

```bash
scripts/vm-run.sh              # GTK window, GPU acceleration
scripts/vm-run.sh --sdl        # SDL window instead
scripts/vm-run.sh --no-gl      # no GPU acceleration
scripts/vm-run.sh --help
```

`VM_CPUS` (default 6) and `VM_MEM` (default 6G) set the VM size.

- **adb:** `adb connect localhost:5555`. A `userdebug` build asks for authorization in the VM window. GRUB's **Settings** menu also has a persistent "insecure ADB" switch.
- **fastboot:** port 5554 is forwarded for fastbootd in Recovery.
- **Boot menu:** the first GRUB entry boots Android with Mesa graphics. With `--no-gl`, choose **Advanced options** and a "Mesa swrast" or "Swiftshader" entry.
- **Serial console:** GRUB text and kernel messages appear in the terminal that runs `vm-run.sh` (or in `~/aosp/vm/serial.log` with `--serial-log`).
- **Android shell console:** `socat - UNIX-CONNECT:$HOME/aosp/vm/console.sock`
- **logcat:** `~/aosp/vm/logcat.log`
- **Control from the host:**
  ```bash
  scripts/qmp.py status
  scripts/qmp.py screenshot shot.png
  scripts/qmp.py key down down ret
  scripts/qmp.py powerdown
  ```

To start over with a fresh VM, run `scripts/vm-create.sh --force`. This wipes the system disk, userdata and UEFI variables.

## Known issues

- **`--headless` with GPU acceleration crashes on exit.** On this host (QEMU 11.1.2, Mesa 26.2.4) QEMU segfaults inside Mesa while exiting. Shut the guest down first with `scripts/qmp.py powerdown`, or add `--no-gl`. The windowed modes exit cleanly.
- **The `virtio_*` targets are not officially supported** by LineageOS, and the AOSP product is less exercised than the LineageOS one.
- **Wiki-listed issues:** wrong display colours with Swiftshader graphics, and broken video playback with Mesa graphics.

## Files

| File | Purpose |
|---|---|
| `docker/Dockerfile` | Build environment |
| `scripts/env.sh` | Paths and settings shared by all scripts |
| `scripts/image-build.sh` | Builds the Docker image |
| `scripts/container.sh` | Runs a command or shell in the build container |
| `scripts/sync.sh` | `repo init` and `repo sync` |
| `scripts/build-kernel.sh` | Stage 1: prebuilt kernel |
| `scripts/build-aosp.sh` | Stage 2: Android disk image |
| `scripts/vm-create.sh` | Creates the VM disks |
| `scripts/vm-run.sh` | Starts QEMU |
| `scripts/qmp.py` | Screenshots, key presses, power control |
| `docs/lineageos-x86_64-qemu.md` | The initial investigation; parts are superseded by this README |

## Sources

- LineageOS wiki, "Building and installing for libvirt QEMU virtual machine": https://wiki.lineageos.org/libvirt-qemu
- Device trees (branch `lineage-24.0`): https://github.com/LineageOS/android_device_virt_virtio_x86_64, https://github.com/LineageOS/android_device_virt_virtio-common, https://github.com/LineageOS/android_device_virt_virt-common, https://github.com/LineageOS/android_device_mainline_common
- Community QEMU launcher for the same disk images: https://github.com/jqssun/android-lineage-qemu
