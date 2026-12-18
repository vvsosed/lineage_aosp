# Android 17 from the LineageOS source tree: a QEMU VM, a notebook and a tablet

[![Licence: Apache-2.0](https://img.shields.io/badge/licence-Apache--2.0-blue.svg)](LICENSE)

Scripts, device configurations and patches that build Android 17 from the LineageOS source tree (`lineage-24.0`) in a Docker container, for three machines:

| Machine | Products | State on 2026-12-01 | Guide |
|---|---|---|---|
| QEMU VM (UEFI → GRUB → kernel → Android, virtio hardware) | `aosp_vm_x86_64`; Android Automotive: `aosp_virtio_x86_64_car` | Built and booted in November 2026. Their build output was removed on 2026-11-29: each needs a full build again | This file; `docs/lineageos-x86_64-qemu.md`; `docs/automotive.md` |
| Notebook, Xiaomi Mi Laptop 15.6 (TM1709) | `aosp_tm1709_car` (Android Automotive); `aosp_tm1709` (PC) | Runs the car product from an SSD in its M.2 slot since 2026-11-17, updated over adb; last build 2026-12-17. The image also has the drivers of Intel NUCs; no NUC has run it yet (`docs/notes/intel-pc.md`). The PC product has not been built since 2026-11-14 | `docs/notebook.md`, `docs/automotive.md` |
| Tablet, Lenovo Tab P11 LTE (TB-J606L) | `lineage_J606L`, `lineage_J606L_car` (LineageOS) | Runs the car product since 2026-12-01 | `docs/lenovo-tab-p11-lte.md` |

This file is the guide to the build environment and to the VM, with a short section for each other machine. `scripts/check.sh` checks the scripts and runs every test that needs no device (`tests/README.md`).

## The VM: an AOSP product in QEMU

An AOSP-flavoured Android 17 that runs in stock QEMU as a PC-style VM (UEFI → GRUB → kernel → Android) on virtio hardware.

- **Product:** `aosp_vm_x86_64`, defined in this project (`device/vm/products/`). It is LineageOS's `aosp_virtio_x86_64` product (device tree `virtio_x86_64`, branch `lineage-24.0`) plus the few settings and packages that an AOSP product lacks in the LineageOS tree (listed in `device/shared/products/aosp_in_lineage_tree.mk`); upstream's product does not build without them.
- **What "AOSP" means here:** the apps and product configuration are stock AOSP, without LineageOS's apps, branding or updater. The platform repositories are still LineageOS's forks of AOSP, and their framework needs LineageOS's platform library and settings provider, so those two are included.
- **No prebuilt images exist.** You build it; expect a download of tens of GB and a build of several hours.
- **It works:** built and booted on 2026-11-14 (table below).

### Status of the VM (2026-11-14)

**Removed on 2026-11-29** to free space for the tablet port: the build output of the VM (`virtio_x86_64`), the car VM (`virtio_x86_64_car`) and the PC notebook product (`tm1709`), `~/aosp/vm-car`, `~/aosp/vm-ssd` and the SD card files of `~/aosp/vm`. The images of those products named in the tables here and in `docs/notebook.md` and `docs/automotive.md` no longer exist: each needs a full build again (about an hour). The notebook's car build and the PC VM's disks in `~/aosp/vm` are still there.

| Step | State on this machine |
|---|---|
| Build container image | Done and checked |
| QEMU launcher | Done and checked with the built image, in the default (SDL) window, in the GTK window and with `--card`; `--headless` and `--no-gl` have not been run with a built image |
| Source sync | Done on 2026-11-14: 1,239 projects, `.repo` is 35 GB. It needed two restarts: after a network outage, and after the first restart turned out to fetch full histories (fixed in `sync.sh`) |
| Kernel stage | Done on 2026-11-14 in 13 minutes: kernel 6.18.32 and 112 modules in `device/virt/kernel-virtio/6.18/x86_64/`. The first attempt stopped after 5 minutes because of the output directory (see "Where the build output goes") |
| Android build | Done on 2026-11-14: `disk-vda.img` (13 GiB) from 171,409 build steps, about 3 h 20 min of building in three runs. The first run used the default parallelism and ran out of memory at 79% after 2 h 18 min; the rest ran with `BUILD_JOBS=8` (50 and 10 minutes). Five problems that only AOSP products have in this tree stopped earlier starts; all are fixed in `device/shared/products/aosp_in_lineage_tree.mk` and `scripts/env.sh` |
| VM boot, adb | Done on 2026-11-14. First boot takes 3.5 minutes (it formats userdata and unpacks the system modules), later boots 25-35 seconds. Android 17 (SDK 37) with kernel 6.18.32 shows the lock screen and launcher at 1280x800, drawn by the host GPU; adb, Settings and the network work. `ro.product.name` is `aosp_vm_x86_64` and there is no LineageOS version |

This table is updated as steps complete.


## The notebook: Xiaomi Mi Laptop 15.6 (TM1709)

Built on top of the VM build: the same source tree, a notebook device configuration (`device/x86_64_pc/tm1709/`), a disk image with two slots, and one disk that holds Android and its user data, an SSD in the notebook's M.2 slot. A new build is installed over adb into the unused slot while Android runs. **`docs/notebook.md`** has the hardware table, the steps, every build that was installed and what an update does not protect against.

```bash
AOSP_DEVICE=tm1709_car BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh diskimage-vda otapackage   # image and update package
scripts/notebook-update.py ADDRESS --reboot    # install into the unused slot over adb, restart, wait for the result
scripts/notebook-check.py ADDRESS              # does every system file of the running boot match the build?
```

## Android Automotive, for the VM and for the notebook

The same two machines with AOSP's car product in place of the PC one (`AOSP_DEVICE=virtio_x86_64_car`, `tm1709_car`): the car launcher with a map card, Google Maps with microG as preinstalled apps, and on the notebook a camera, Files and Gallery, USB sticks, the internal hard disk, films decoded on the GPU. **`docs/automotive.md`** has the state tables, the map card, the apps and the known problems.

```bash
AOSP_DEVICE=virtio_x86_64_car BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh
AOSP_DEVICE=virtio_x86_64_car scripts/vm-create.sh && AOSP_DEVICE=virtio_x86_64_car scripts/vm-run.sh   # only one VM at a time: all use port 5555
scripts/car-map.sh ADDRESS                     # Organic Maps into the map card, or the repair of a white or red card
```

## The tablet: Lenovo Tab P11 LTE (TB-J606L), LineageOS

A LineageOS product this time, not an AOSP one: `lineage_J606L`, LineageOS 24.0 userdebug with the vendor files of Lenovo's last firmware (S320435, Android 11), device folder `device/arm64_tablet/J606L/` of this project, kernel `kernel/lenovo/sm6115` built with the system. **`docs/lenovo-tab-p11-lte.md` is the guide**: the pieces, the install, the way back to Lenovo's firmware, what the first install took, and the tablet's state.

```bash
scripts/tab-firmware.sh ZIP                                        # once: Lenovo's firmware, checked
scripts/container.sh scripts/tab-extract.sh                        # once: Lenovo's files into the tree
AOSP_DEVICE=J606L PRODUCT_PREFIX=lineage BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh
AOSP_DEVICE=J606L_car BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh   # Android Automotive variant, lineage_J606L_car
scripts/tab-flash.sh ~/aosp/out/target/product/J606L                # prints what it would do; --yes does it (erases the tablet)
scripts/tab-check.sh                                               # read only: one line per piece of hardware
scripts/tab-apps.sh                                                # Aurora Store, Google Maps, YouTube, VLC, Firefox over adb (--dry-run: checks only)
```

| Piece | State |
|---|---|
| Build (`lineage_J606L`) | Builds. The first build about five and a half hours (it stopped once at the kernel); since then 7-13 minutes after a change of the device folder or of a patch, an hour after a change of the Soong namespaces. The Soong analysis needs a memory limit on this 62 GB machine (`patches/build/soong/0001`) |
| Install (`scripts/tab-flash.sh`) | Done on 2026-11-29, slot a; the fastbootd half by hand after the script stopped there (fixed since) |
| First boot | Stopped behind Lenovo's logo; four faults of the display and power services found and fixed that night (the guide's table). Boots since 22:49 UTC on 2026-11-29 (boot complete 36-52 s after the restart), overnight with the debug boot image (`~/aosp/tab/debug-boot/`); since 06:16 UTC on 2026-11-30 with the build's own boot image: screen on 22 s after the kernel started, `tab-check.sh` 0 problems |
| SELinux | Enforcing since 23:54 UTC on 2026-11-29 (debug boot image), and since 06:16 UTC on 2026-11-30 with the build's own boot image: its precompiled policy, `ro.debuggable=0`, `ro.adb.secure=1`; no refusal in that boot but the check's own reads |
| Hardware | Screen, GPU, Wi-Fi, 34 sensors, battery, 2 cameras; the user heard the sound, saw the camera's picture and turned the screen off and on with the power button (2026-11-30: "Everything work good") and used the touch screen. The pen not tried by hand. Some boots had no sound (a start-up race of the framework with audioserver); fixed by a 20 s wait, installed at 11:37 UTC on 2026-11-30, the user: "Sounds normal" |
| Mobile network | The SIM is read; the mobile network still gives emergency calls only (LTE cause 15 the night before); the only registration is the modem's over Wi-Fi (IWLAN). Mobile data off. The user thinks the SIM has mobile data; whether LTE worked on Lenovo's firmware is not known |
| Updates over adb | Not done |
| Apps | microG (Services and Companion) in the image since the build of 12:22 UTC on 2026-11-30, on the tablet since 12:30 UTC: Google's signature granted, network and fused location provider, permissions and battery exemption from the start. Aurora Store, Google Maps, YouTube, VLC and Firefox installed by `scripts/tab-apps.sh` at 12:32 UTC (checksum and pinned maker's certificate per file); each started once with no crash. Maps shows the user's position by GPS (first fix 63 s); YouTube plays once microG's device registration and SafetyNet are on (microG Settings); Firefox opens pages; Aurora Store searches; VLC plays Xvid films |
| Video and sound formats | Since 2026-11-30 LineageOS's FFmpeg codec service decodes Xvid/DivX, MPEG-2, AC-3, ALAC and MP2 (Android switched to AIDL Codec2 for it); Qualcomm's hardware keeps H.264, HEVC and VP9. Tested on the tablet; the user: VLC and Gallery play the Xvid films with sound, YouTube plays |
| Android Automotive (`lineage_J606L_car`) | Since 2026-12-01 a second product beside the tablet's, in `device/arm64_tablet/J606L_car/` with its own output `out/target/product/J606L_car/`: the tablet's device folder with AOSP's car interface, the phone part (LTE, telephony), the screen turned to landscape. Builds (first build 60 minutes, rebuilds 8-15 minutes); the build output check passes (the tablet's 2,038 vendor files and every property of the tablet's build, the guide's section). Installed on the tablet on 2026-12-01 with an erase; the first build restarted for ever (R8 had made a default method of `services.jar` abstract: `SYSTEM_OPTIMIZE_JAVA := false` now), the build of 11:20 UTC boots: car home screen with Maps, landscape 2000x1200, Adreno GPU, car service and vehicle HAL, sensors, SIM, enforcing, no crash. Build's own boot image back, adb's dialog works under the car interface, `tab-check.sh` clean; the radio reported voice in service on UMTS (on the tablet build the network refused this SIM; no call tried). Picture upright and touch right (the user); cameras and motion sensors turned with the display since the build of 12:43 UTC (two patches of Android's camera and sensor services, switched on by the car product); speakers in the landscape arrangement since the build of 19:51 UTC (left and right heard right by the user; a third patch and the amplifier library, which now resends the arrangement at every start); default notification sound and network location since 14:00 UTC; the Driver starts by itself after a restart since the builds of 18:57 and 19:33 UTC on 2026-12-02 (before them, "Android is starting…" stayed until a tap: a fourth patch, switched on by the car product); the USB debugging dialog's "Always allow" checkbox below the fingerprint since the build of 20:02 UTC (a framework overlay of the product; seen right by the user), reworked after a code review in the build of 20:40 UTC (not yet looked at); not yet checked: the pen (none at hand), Bluetooth, a call |

The tablet's build output is in `out/target/product/J606L/`; its partitions' copy (`persist`, `modemst1/2`, `fsg`, `fsc`, holding the IMEI), Lenovo's firmware and the debug images are outside git (the guide's first table).

## Requirements

- x86_64 Linux host with KVM (`/dev/kvm`), a CPU with SSE 4.2
- Docker (your user in the `docker` group), QEMU, OVMF (`edk2-ovmf`), `adb`
- 64 GB RAM. That is not enough for the default build parallelism on a 24-thread CPU; build with `BUILD_JOBS=8`
- Disk: roughly 150-200 GB for the source; the build output is 133 GB after the VM build, 177 GB with the notebook build added, and about 30 GB more with the two Android Automotive builds

Nothing needs `sudo` if those are in place.

## Building on your own PC

```bash
git clone https://github.com/vvsosed/lineage_aosp.git && cd lineage_aosp
cp local.env.example local.env     # then set AOSP_ROOT in it: the folder for the source tree
scripts/check.sh                   # seconds; every line must say ok or skip
```

Git ignores `local.env`, so your folders stay on your PC. Two of them matter:

| In `local.env` | What goes there | Default |
|---|---|---|
| `AOSP_ROOT` | The source tree, 150-200 GB. A hard disk will do | None: the scripts that need it stop and say so |
| `AOSP_WORK` | Build output, compiler cache, logs, VM disks: about 170 GB for the VM. An SSD if you can | `~/aosp` |

Any other variable of `scripts/env.sh` can be set there too, `BUILD_JOBS=8` for example. A variable in the environment wins over the file, so one command can differ: `AOSP_DEVICE=tm1709 scripts/container.sh ...`. `scripts/env_settings.py NAME` prints the value that the scripts use.

Then follow the steps below. What each machine needs besides the source:

| Machine | Besides the source |
|---|---|
| VM | Nothing |
| Android Automotive (VM, notebook) | Builds without anything; the map card needs the APK files of microG and Google Maps, speech output those of Google's engine (`docs/automotive.md`) |
| Notebook | Nothing more, but the image is for this one model. For another PC start with its hardware: `docs/hardware/collect-hw.sh` |
| Tablet | Lenovo's firmware package and the same APK files (`docs/lenovo-tab-p11-lte.md`) |

A full build on a second PC has not been tried yet. Tested on 2026-12-17, with an empty home and both folders in new places: the checks, the container and the start of the first source sync.

## Layout

The documents write `~/aosp` for `AOSP_WORK`; with another folder in `local.env`, read that instead.

| What | Path |
|---|---|
| Source tree (`AOSP_SRC`) | `lineage-24.0` in `AOSP_ROOT` |
| Build output (`AOSP_OUT`) | `~/aosp/out`; inside the container it is also mounted at `out` in the source tree |
| ccache (30 GB cap) | `~/aosp/ccache` |
| Container home | `~/aosp/home` |
| Logs of detached steps | `~/aosp/logs` |
| VM disks | `~/aosp/vm` |
| Apps that are downloaded, not built | `~/aosp/apps` (`organicmaps/`, `microg/`, `googlemaps/`, `googletts/`) |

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
#    (BUILD_JOBS=8: with 64 GB of RAM the default parallelism runs out of memory)
BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh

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

`repo sync` prints progress only to a terminal, so the sync log stays nearly empty. To see progress, count the finished repositories with a dry run of the reset script (it removes nothing without `--apply`):

```bash
scripts/container.sh bash -c 'cd "$AOSP_SRC" && repo list --all' > /tmp/repo-list.txt
scripts/reset-unfetched.py --list /tmp/repo-list.txt
```

### Where the build output goes

The build writes to the standard `out` directory inside the source tree. In the container that directory is a mount of `~/aosp/out`, so the output can be on a fast disk while the source stays on a slow one. Do not set `OUT_DIR`: with an absolute output path, Android 17's build executor (siso) stops within minutes with `failed to load @config//main.star`. On the host, `out` in the source tree is an empty directory.

### Why the build has two stages

Only `lineage_*` products can build the kernel inline. The AOSP product takes a prebuilt kernel from `device/virt/kernel-virtio/`, and no public prebuilt exists. So:

1. `build-kernel.sh` selects the LineageOS product, applies the patches, runs `m prebuilt-kernel-repo`, and copies the result into `device/virt/kernel-virtio/`.
2. `build-aosp.sh` hides the kernel source's top-level `Makefile` (renames it to `Makefile.parked`) so the prebuilt is used, selects the AOSP product (`aosp_vm_x86_64`) through environment variables, and runs `m diskimage-vda`. `build-kernel.sh` and `sync.sh` rename it back.

The kernel source directory itself has to stay in the tree: the build records the revision of every repository (`repo manifest -r`), and that fails if a repository's directory is missing.

### If the AOSP product will not build

Build the LineageOS product instead. It is the one the LineageOS wiki documents:

```bash
PRODUCT_PREFIX=lineage scripts/container.sh -d aosp-build scripts/build-aosp.sh
```

Other switches, set on the host before `container.sh`:

| Variable | Effect |
|---|---|
| `BUILD_JOBS=8` | Limit build parallelism. Needed on this machine: at the default (26 jobs on 24 threads) the build used all 64 GB of RAM. With 8 jobs 25-29 GB stayed free |
| `SYNC_JOBS=4` | Sync parallelism (default 8) |
| `AOSP_DEVICE=tm1709` | Build for the notebook instead of the VM (kernel stage and Android build) |
| `AOSP_DEVICE=virtio_x86_64_car`, `AOSP_DEVICE=tm1709_car` | Android Automotive for the VM or the notebook (Android build, `vm-create.sh`, `vm-run.sh`, `qmp.py`; no kernel stage) |
| `TARGET_NO_KERNEL_OVERRIDE=true` | Skip LineageOS's kernel makefile, if it stops with `NO KERNEL` |

## Using the VM

```bash
scripts/vm-run.sh              # SDL window, GPU acceleration, 1280x800
VM_RES=1920x1080 scripts/vm-run.sh
scripts/vm-run.sh --gtk        # GTK window instead (see the note on screen size)
scripts/vm-run.sh --no-gl      # no GPU acceleration
scripts/vm-run.sh --help
```

`VM_CPUS` (default 6) and `VM_MEM` (default 6G) set the VM size, `VM_RES` (default `1280x800`) the screen size.

- **adb:** `adb connect localhost:5555`. This build does not ask for authorization. `adb root` does not work (LineageOS's `adbd` asks a LineageOS service that this product does not have); use `adb shell su 0 COMMAND` instead.
- **Shut down:** `adb shell reboot -p`. QEMU exits when the guest powers off.
- **Screenshot:** `adb exec-out screencap -p > shot.png`
- **fastboot:** port 5554 is forwarded for fastbootd in Recovery.
- **Boot menu:** the first GRUB entry boots Android with Mesa graphics. With `--no-gl`, choose **Advanced options** and a "Mesa swrast" or "Swiftshader" entry.
- **Screen size:** Android takes the screen mode that QEMU reports as preferred when it boots. The SDL window reports `VM_RES`. The GTK window reports its own size, which is 640x480 at that moment; with `--gtk`, set a size in GRUB under **Settings → Display resolution** (it is remembered). The density is set in the same menu (default 160).
- **Serial console:** GRUB text and kernel messages appear in the terminal that runs `vm-run.sh` (or in `~/aosp/vm/serial.log` with `--serial-log`).
- **Android shell console:** `socat - UNIX-CONNECT:$HOME/aosp/vm/console.sock`
- **logcat:** `~/aosp/vm/logcat.log` (crash reports only)
- **Control from the host:**
  ```bash
  scripts/qmp.py status
  scripts/qmp.py key down down ret     # key presses, for example in the GRUB menu
  scripts/qmp.py screenshot shot.png   # works in the firmware and GRUB only; fails with "no surface" once Android draws with the GPU
  scripts/qmp.py powerdown             # presses the power button: Android turns the screen off (and does not turn it on again); the notebook's car image opens its power menu
  scripts/qmp.py quit                  # stops QEMU at once, like pulling the plug
  ```

To start over with a fresh VM, run `scripts/vm-create.sh --force`. This wipes the system disk, userdata and UEFI variables.

## Known issues

- **`--headless` with GPU acceleration crashes on exit.** On this host (QEMU 11.1.2, Mesa 26.2.4) QEMU segfaults inside Mesa while exiting (seen in the dry run without Android). Shut the guest down first with `adb shell reboot -p`, or add `--no-gl`. The windowed modes exit cleanly.
- **The GPU must sit at PCI address `00:01.0`.** The guest's SELinux policy identifies the GPU by its PCI address. At any other address Android silently falls back to software rendering, and SystemUI and the launcher then crash in a loop behind a black screen, although `sys.boot_completed` is 1. `vm-run.sh` pins all PCI addresses for this reason; a device added after `--` should be given an `addr=` of `0b.0` or higher.
- **SurfaceFlinger aborts once at every boot** ("couldn't find an OpenGL ES implementation") and is restarted. It starts before the device's GPU detection has run. This costs a second or two and is not specific to the AOSP product.
- **In the VM a place card with photos stops Google Maps' picture** (seen on 2026-11-18 with the build of 10:20 UTC; older builds were not checked). The first such card of an app process (a click on a country or a town) makes the host's 3D renderer reject one of the app's drawing commands (`vrend_create_sampler_view: Invalid number of layers (-1) or zero levels requested` and `context error reported N "RenderThread" Illegal command buffer` in `$VM_DIR/qemu.out`; nothing in Android's log), and from then on it ignores what that process draws for its panels: the screen keeps the old card while the app goes on (`uiautomator dump` shows the real state), and the map can turn black. `am force-stop --user 10` of `com.google.android.apps.maps` and of `com.android.car.carlauncher` starts a working one. A pin dropped with a long press has a card without photos and is safe. The notebook draws with its own Intel GPU, without that renderer.
- **Settings shows "LineageOS version: Unknown".** The Settings app is LineageOS's fork; the AOSP product has no LineageOS version.
- **SELinux denials for `lineagehardware` and `lineageglobalactions`** appear in the log: LineageOS's framework and SystemUI look for LineageOS services that this product does not start. Nothing depends on them here.
- **The `virtio_*` targets are not officially supported** by LineageOS, and the AOSP product is less exercised than the LineageOS one.
- **Wiki-listed issues:** wrong display colours with Swiftshader graphics, and broken video playback with Mesa graphics.

## Files

| File | Purpose |
|---|---|
| `docker/Dockerfile` | Build environment |
| `local.env.example` | Template of `local.env`, the folders and settings of your PC |
| `scripts/env.sh` | Paths and settings shared by all scripts; reads `local.env` |
| `scripts/env_settings.py` | The same settings for the Python scripts and for any other shell: prints the value of a variable |
| `scripts/image-build.sh` | Builds the Docker image |
| `scripts/container.sh` | Runs a command or shell in the build container |
| `scripts/sync.sh` | `repo init` and `repo sync` |
| `scripts/reset-unfetched.py` | Called by `sync.sh`: makes never-finished repositories new again so they are fetched without history; a dry run reports sync progress |
| `scripts/build-kernel.sh` | Stage 1: prebuilt kernel |
| `scripts/build-aosp.sh` | Stage 2: Android disk image |
| `scripts/vm-create.sh` | Creates the VM disks |
| `scripts/vm-run.sh` | Starts QEMU. `--card FILE` boots a notebook disk file from an emulated USB reader, with `--sata` or `--nvme` from an internal SATA or NVMe disk; `--net e1000e` or `igb` gives the VM an Intel network card |
| `scripts/qmp.py` | Screenshots, key presses, power control |
| `device/vm/products/` | This project's AOSP product for the VM; copied into the source tree by the build scripts |
| `device/shared/products/` | What several machines' products use: the settings an AOSP product needs in the LineageOS tree, the car base, the board setting for the preinstalled apps, the overlays; copied into the source tree by the build scripts |
| `scripts/card-write.sh` | Notebook: writes the disk image to an SD card or an SSD (on USB, or with `--internal` a SATA or NVMe disk inside the computer; or a test file) and adds the `bootlog` and `userdata` partitions |
| `scripts/notebook-update.py` | Notebook (two-slot image): installs a new build over adb into the unused slot, while Android runs; user data stays. `--reboot` restarts into it and waits for the result |
| `scripts/card-check.py` | Notebook: compares a card (or a test file) with the image it was written from, partition by partition, copies the small partitions Android writes to, and extracts the boot logs. Reads only |
| `scripts/notebook-check.py` | Notebook: checks the running Android over adb: where the system disk is (USB or internal SATA), on USB the card reader setting and whether the reader is closed to Android's USB service, the other internal disk and where Android has mounted it (builds before 2026-11-19: the line of the guard that detached it), kernel log (a USB device that was reset or unplugged counts as an error only while the system disk is on USB), processes that crashed or were declared "not responding" since the boot, crashes, and every system file and every file inside the mounted modules against the build output. Can restart the notebook N times and check each boot |
| `device/x86_64_pc/tm1709/configs/bootlog/` | Notebook: service that keeps the kernel log and logcat of the last three boots on the `bootlog` partition (`/mnt/vendor/bootlog`; `/cache/bootlog` in single-slot images), and the kernel's last messages of a boot that ended in a kernel crash |
| `device/x86_64_pc/tm1709/rootfiles/` | Notebook: the root service that shows Android's own folders (`/`) to the Files app as the storage "Android system"; its source says what is shown, what is left out and what cannot be changed |
| `scripts/notebook-firmware.sh` | Notebook and Intel NUCs: copies the firmware files that the source tree lacks (Bluetooth, graphics, Intel Wi-Fi) from this PC into the device configurations |
| `scripts/car-map.sh` | Android Automotive: installs Organic Maps on a running build (VM or notebook) and puts it into the map card of the home screen. Where Google Maps has the card, it only repairs a white or red card (app not running, its window outside the card, or hidden behind the home screen) |
| `scripts/speech-files.sh` | Android Automotive: fetches the files of Google's text-to-speech engine from a running VM into `~/aosp/apps/googletts/` and checks them (complete, one version, Google's signature) |
| `device/x86_64_pc/tm1709/` | Notebook: device configuration, layered on LineageOS's `virtio_x86_64` device; copied into the source tree by the build scripts |
| `device/x86_64_pc/intel_pc/` | Drivers and firmware of other Intel PCs, the Intel NUCs, for the same image as the notebook's (`docs/notes/intel-pc.md`) |
| `device/shared/products/aosp_car.mk` | Android Automotive: what the VM's and the notebook's car products inherit in place of AOSP's PC/tablet base, with the reasons for each setting |
| `device/shared/products/rro/` | Android Automotive: this project's CarService settings (no demo "user notice" at first start), and the launcher setting that puts Organic Maps into the map card |
| `device/vm/virtio_x86_64_car/`, `device/x86_64_pc/tm1709_car/` | Android Automotive: the two car devices, each a thin layer over the PC device |
| `device/shared/apps/google/` | Android Automotive and the tablet: the definitions that make microG and Google Maps preinstalled apps, with their permissions. The APK files stay in `~/aosp/apps/`; the build copies both into the source tree when the files are there |
| `device/shared/apps/googletts/` | Android Automotive: the definitions that make Google's text-to-speech engine a preinstalled app. Its files stay in `~/aosp/apps/googletts/`, as above |
| `device/shared/products/BoardConfigLocalApps.mk` | Android Automotive and the tablet: the one board setting those apps need (microG's native libraries are installed next to its APK as plain files) |
| `patches/` | Changes to the source tree itself (thirty-eight on 2026-12-17, each listed with what it does in `docs/notes/patches.md`), one file per change with its reason at the top, under the path of the repository it applies to. Applied by `build-aosp.sh` and `build-kernel.sh` (a patch to the kernel needs the kernel stage), taken out by `sync.sh` before it runs `repo sync`. A patch can be edited or removed here: the build keeps a copy of what it applied in the source tree (`.project-patches`) and takes the old version out first |
| `docs/hardware/collect-hw.sh` | Collects a computer's hardware inventory (run it there, under any Linux) into `docs/hardware/<model>/` |
| `docs/hardware/tm1709/` | Notebook: its hardware inventory |
| `docs/lineageos-x86_64-qemu.md` | The procedure that worked, in detail: commands under each script, problems and their causes, measured times and sizes |
| `docs/notebook.md`, `docs/automotive.md`, `docs/lenovo-tab-p11-lte.md` | The guides to the notebook, to the Android Automotive builds and to the tablet, each with its state tables |
| `docs/notes/` | One note per topic with the history: what was built and measured, what went wrong and why. `CLAUDE.md` has the list |
| `scripts/check.sh` | Checks the syntax of every script and runs the tests that need no device; `--tree`, `--images` and `--all` add the tests that read the source tree and the build output |
| `tests/` | Every test and test tool, by machine and topic (`tests/README.md`); `tests/build-dex.sh` builds the programs that tests run on a device |
| `manifests/lineage_aosp.xml` | The four projects that this repository adds to the source tree, each pinned to a commit; copied into the tree by `sync.sh` |
| `scripts/sync-projects.sh` | Fetches or updates only the named projects of the tree, and moves nothing else |
| `device/arm64_tablet/J606L/`, `device/arm64_tablet/J606L_car/` | Tablet: the device folder of `lineage_J606L` and the thin one of its Android Automotive product |
| `scripts/tab-firmware.sh`, `scripts/tab-extract.sh` | Tablet: unpack Lenovo's stock package on the host; put its proprietary files into the source tree (in the container) |
| `scripts/tab-flash.sh` | Tablet: installs a build on slot a over fastboot; prints the commands, and runs them only with `--yes` (which erases the tablet) |
| `scripts/tab-check.sh` | Tablet: reads over adb whether each piece of hardware works; changes nothing |
| `scripts/tab-apps.sh`, `scripts/apk-signers.java` | Tablet: installs the apps that are downloaded, not built, after comparing each file's signers with a pinned certificate |

## Licence

This project's own files are under the Apache License 2.0 (`LICENSE`), the licence of AOSP and LineageOS. These keep their own terms:

- `patches/`: each patch changes another project and is under that project's licence (FFmpeg's LGPL, the kernel's GPL-2.0, Apache 2.0 for most of the rest).
- `device/x86_64_pc/tm1709/firmware/`: Intel's and Realtek's firmware from linux-firmware, with their licence files beside them.
- Files with a notice of their own (The Linux Foundation's BSD-3-Clause files under `device/arm64_tablet/J606L/configs/` and the carrier list in its `rro_overlays/`) and configuration files taken from Lenovo's firmware or from upstream device trees: their owners' terms, as in LineageOS's device trees. None of Lenovo's binaries are here: `tab-extract.sh` takes them from the user's own copy of the stock package into `vendor/lenovo/J606L` of the source tree.

## Sources

- LineageOS wiki, "Building and installing for libvirt QEMU virtual machine": https://wiki.lineageos.org/libvirt-qemu
- Device trees (branch `lineage-24.0`): https://github.com/LineageOS/android_device_virt_virtio_x86_64, https://github.com/LineageOS/android_device_virt_virtio-common, https://github.com/LineageOS/android_device_virt_virt-common, https://github.com/LineageOS/android_device_mainline_common
- Community QEMU launcher for the same disk images: https://github.com/jqssun/android-lineage-qemu
