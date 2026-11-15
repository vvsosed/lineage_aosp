# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repository is

Operations scripts, not an application. They build an AOSP product for LineageOS's `virtio_x86_64` device (`aosp_vm_x86_64`, a thin wrapper around upstream's `aosp_virtio_x86_64`) from the LineageOS `lineage-24.0` source tree inside a Docker container, then run the result in stock QEMU as a UEFI/GRUB VM. `README.md` is the user-facing guide and holds a **Status table** of which steps have actually been run on this machine. Check it before trusting a script, and update it when a step is verified.

There is no test suite, linter or build system for the repository itself. The only static check is:

```bash
for f in scripts/*.sh; do bash -n "$f"; done
```

Real verification means running the step and reading its log.

## Commands

```bash
scripts/image-build.sh                                   # build the Docker image
scripts/container.sh                                     # interactive shell in the container
scripts/container.sh -d aosp-sync   scripts/sync.sh          # source sync (hours)
scripts/container.sh -d aosp-kernel scripts/build-kernel.sh  # stage 1: kernel
BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh   # stage 2: Android -> disk-vda.img
AOSP_DEVICE=virtio_x86_64_car BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh   # Android Automotive, VM
AOSP_DEVICE=tm1709_car BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh          # Android Automotive, notebook
scripts/vm-create.sh                                     # VM disks from disk-vda.img (--force wipes the VM)
scripts/vm-run.sh                                        # start QEMU (--gtk, --no-gl, --headless, --serial-log, --card FILE; VM_RES=1280x800)
scripts/qmp.py status | screenshot F.png | key down ret | powerdown | quit
adb connect localhost:5555; adb shell reboot -p          # reach the VM; shut it down (QEMU then exits)
scripts/notebook-check.py ADDRESS                        # notebook: was the running boot read correctly from the card?
```

To start the VM from a tool call, detach it, and capture QEMU's exit code:

```bash
setsid -f nohup bash -c 'scripts/vm-run.sh --serial-log; echo "qemu exit=$?"' > ~/aosp/vm/qemu.out 2>&1 < /dev/null
```

Boot is complete when `adb shell getprop sys.boot_completed` prints 1 (first boot 3.5 minutes, later 25-35 seconds). That alone does not prove the screen works: also check `adb shell dumpsys SurfaceFlinger | grep GLES:` (must name `virgl`, not `llvmpipe`) and look at `adb exec-out screencap -p > shot.png`.

Watching a detached step (logs go to `~/aosp/logs/NAME.log`; the container is kept after exit so its exit code can be read):

```bash
docker inspect -f '{{.State.Status}} exit={{.State.ExitCode}}' aosp-build
docker wait aosp-build        # blocks until it exits; run this in the background to be notified
```

`repo sync` prints progress only to a terminal, so `aosp-sync.log` stays nearly empty. For progress, count finished repositories with a dry run of the reset script (it removes nothing without `--apply`):

```bash
scripts/container.sh bash -c 'cd "$AOSP_SRC" && repo list --all' > /tmp/repo-list.txt
scripts/reset-unfetched.py --src /media/SosedData2/aosp/lineage-24.0 --list /tmp/repo-list.txt
```

The size of `.repo` alone is not a reliable indicator: on 2026-11-14 most of its growth was unwanted full-history data (see below).

## Architecture

### Host side and container side

- **Host:** `image-build.sh`, `container.sh`, `vm-create.sh`, `vm-run.sh`, `qmp.py`, and for the notebook `card-write.sh`, `card-check.py` (read-only comparison of a card with its image; the user runs it with `sudo`), `notebook-check.py` (checks the running notebook over adb), `notebook-firmware.sh`. With `AOSP_DEVICE=virtio_x86_64_car` the three VM scripts use `~/aosp/vm-car`; only one VM can run at a time (both forward port 5555).
- **Container:** `sync.sh`, `build-kernel.sh`, `build-aosp.sh`. They call `require_container` and refuse to run on the host.

`scripts/env.sh` is the single source of paths and settings; every script sources it. `container.sh` mounts the directories at **identical paths** inside the container and passes settings in with explicit `-e` flags. A new environment variable that a container-side script reads must be added to the `args` list in `container.sh`, or it silently never arrives.

Run multi-hour steps with `container.sh -d NAME`, never in the foreground of a tool call.

### Where the state lives (outside this repository)

| Path | Contents |
|---|---|
| `/media/SosedData2/aosp/lineage-24.0` | Source tree, on an HDD |
| `~/aosp/out` | Build output (`AOSP_OUT`), on the NVMe system disk. `container.sh` mounts it at `$AOSP_SRC/out`; the build uses the relative default `out` |
| `~/aosp/ccache`, `~/aosp/home`, `~/aosp/logs` | ccache, container `$HOME`, step logs |
| `~/aosp/vm` | `vda.qcow2` (system), `vdb.qcow2` (userdata), `OVMF_VARS.fd`, sockets, logs |

These hold hundreds of GB and hours of work. Do not delete or recreate them without asking.

### Why the build has two stages

This is the part that needs several upstream files to understand:

- `vendor/lineage/build/envsetup.sh` exports `LINEAGE_BUILD` only when the product name starts with `lineage_`. Device makefiles branch on it.
- Inline kernel building is enabled only when `LINEAGE_BUILD` is set (`device/mainline/common/optional/options.mk`, and `BoardConfigKernel.mk` is included only for LineageOS builds).
- `device/virt/virtio-common/device-common.mk` picks "source built kernel" whenever `kernel/virt/virtio/Makefile` exists, and otherwise a prebuilt from `device/virt/kernel-virtio/<version>/<arch>/`. The other device makefiles test the same file.
- `vendor/lineage/build/tasks/kernel.mk` is read for every product and tests for the *directory* `kernel/virt/virtio` instead. It is switched off for this project's AOSP products with `TARGET_NO_KERNEL_OVERRIDE := true` (in `device/local/products/aosp_in_lineage_tree.mk`).
- `vendor/lineage/build/tasks/build-manifest_xml.mk` runs `repo manifest -r` during every build. It fails if the directory of any repository in the manifest is missing, so the kernel source cannot simply be moved away.

So `aosp_*` products need a prebuilt kernel and need the kernel source's `Makefile` to be absent while the directory stays:

1. `build-kernel.sh` runs `breakfast $AOSP_DEVICE` (LineageOS product; roomservice fetches the device trees and dependencies), builds `m prebuilt-kernel-repo`, and copies the result to the device's `TARGET_PREBUILT_KERNEL_DIR` under `device/virt/kernel-virtio/` (`6.18/x86_64/` for the VM, `6.18-tm1709/x86_64/` for the notebook). About 13 minutes on this machine.
2. `build-aosp.sh` renames `kernel/virt/virtio/Makefile` to `Makefile.parked` (`kernel_source_hide` in `env.sh`; `build-kernel.sh` and `sync.sh` call `kernel_source_show` to rename it back), then selects the product (`$AOSP_PRODUCT`, by default this project's `aosp_vm_x86_64`, a wrapper around upstream's `aosp_virtio_x86_64`) with `TARGET_PRODUCT` / `TARGET_RELEASE` / `TARGET_BUILD_VARIANT` and an empty `LINEAGE_BUILD`. It does not use `lunch`, because LineageOS's `lunch` runs roomservice (network access, may sync projects); `lunch` has not been tried with the Makefile hidden.

`TARGET_RELEASE` comes from `vendor/lineage/vars/aosp_target_release` (`cp2a` on 2026-11-14). `PRODUCT_PREFIX=lineage` makes `build-aosp.sh` restore the Makefile and build the LineageOS product instead; that was the agreed fallback, and it was not needed: the AOSP product builds and boots.

### Second device: the notebook (`device/xiaomi/tm1709/`)

The Xiaomi Mi Laptop 15.6 configuration lives in this repository, not in the source tree. It is a thin layer over `device/virt/virtio_x86_64` (its `device.mk` and `BoardConfig.mk` include the virtio ones), and `AOSP_DEVICE=tm1709` selects it:

```bash
AOSP_DEVICE=tm1709 scripts/container.sh -d aosp-kernel scripts/build-kernel.sh
AOSP_DEVICE=tm1709 scripts/container.sh -d aosp-build  scripts/build-aosp.sh
```

- `install_project_device` (in `env.sh`, called by both build scripts) copies `device/*/$AOSP_DEVICE` from this repository into the source tree with `rsync --delete`. Edit the files here, never in the tree.
- Product makefiles are read parent first. A variable set in `device/xiaomi/tm1709/device.mk` is visible to the inherited virtio files (this is how `AB_OTA_UPDATER := false` selects the compact layout), but whatever those files assign with `:=` cannot be overridden from it (`TARGET_HAS_BATTERY`, `TARGET_LIGHT_HAL`, `TARGET_SUPPORTS_SUSPEND`, `TARGET_AUDIO_MAINLINE_UCM_PROFILES`). Add the packages directly instead.
- `androidboot.hardware` stays `virtio`; only the fstab is replaced, through `androidboot.fstab_suffix=tm1709`. Partitions are found by GPT name (`androidboot.boot_devices=any` makes init create `/dev/block/by-name/*` for every disk), so `/data` is `by-name/userdata`, the partition that `card-write.sh` appends.
- Firmware goes to `/vendor/firmware`; the kernel reaches it through ueventd (`force_sysfs_fallback`, set in `hardware/mainline/common/dlkm_loader_mainline`).
- Roomservice ignores the notebook device (it only handles device trees listed in a repo manifest), so its dependencies must already be in the tree. They are, because the VM's kernel stage fetched them; on a fresh tree run the VM kernel stage first.
- The image has its own GRUB entries (`device/xiaomi/tm1709/bootmgr/grub/grub-boot.cfg`, ids `android-tm1709` and `android-tm1709-swiftshader`), built on the common config's `boot_android` function, and `android-tm1709` is the default. LineageOS's Intel GPU entries (`device/virt/virtio_x86_64/bootmgr/grub/grub-boot.cfg`) are stale: they use `$kernel_cmdline_boot` and `${boot_ramdisk_filename}`, which nothing defines any more, and stop with `error: Path / is unsupported for boot`. `BoardConfig.mk` filters that file out of `TARGET_GRUB_BOOT_CONFIGS`.
- GRUB finds the card by the label `PERSIST` on partition 4 or 9 of the first three disks (`hd0`-`hd2`) only.
- Testing in the VM: `scripts/card-write.sh IMAGE ~/aosp/vm/card-tm1709.img --size 29G --force`, then `scripts/vm-run.sh --card ...`. The default entry cannot show a picture there (no Intel GPU), so pick the first entry during the 10-second countdown: about 5 seconds after start run `scripts/qmp.py key up up up up up up`, check with `scripts/qmp.py screenshot` (works in GRUB), then `scripts/qmp.py key ret`. The chosen entry is saved in the image's `persist` partition as the new default. First boot of a fresh card image takes 1.5-2.5 minutes.
- The notebook's Intel GPU is at PCI `00:02.0`, which the SELinux policy labels as a GPU (see the GPU address item below).
- Build output for the notebook is `out/target/product/tm1709/`; the kernel stage takes 12 minutes and the Android build 11 minutes when the VM build is already there. Switching between the two devices costs a Soong analysis each time (about 2 minutes, with a short peak above 40 GB of RAM).
- README's notebook tables say what has actually been built and tested. The image booted on the notebook itself on 2026-11-14 (USB reader, Intel graphics entry, GPU acceleration confirmed); battery, brightness and webcam do not work in Android yet.
- Reaching the notebook: it has no fixed address. The user reads it from Settings → About (it must be on the same network as this PC, `192.168.1.x`), or scan the subnet for port 5555; then `adb connect ADDRESS:5555`. Most of `/sys` and `/proc/asound` needs `adb shell su 0 ...` there. Logs of the first boot are in `~/aosp/logs/tm1709-first-boot-2026-11-14/`.

### Android Automotive variants (`virtio_x86_64_car`, `tm1709_car`)

Two more devices, each a thin layer over its PC device: `device/local/virtio_x86_64_car/` and `device/xiaomi/tm1709_car/` hold only a product makefile and a `BoardConfig.mk` that includes the PC device's. They exist as separate devices so that the output goes to its own `out/target/product/<device>/` and the PC images stay (LineageOS does the same for its "go" variant). `AOSP_DEVICE` selects them; `env.sh` derives the product (`aosp_<device>`), the output directory and, for the VM, its own disk directory `~/aosp/vm-car`. They have no kernel stage (`build-kernel.sh` refuses `*_car`): the prebuilt kernel directory is the PC device's.

- `device/local/products/aosp_car.mk` is what both inherit in place of `full_base.mk`: AOSP's car product in four parts (`car_generic_system.mk`, `car_system_ext.mk`, `car_product.mk`, `car_vendor.mk`), LineageOS's `device/lineage/car/lineage_car.mk` and `lineage_car_vendor.mk` (reference Vehicle HAL and audio control HAL with their SELinux rules), the reference radio HAL, and this project's CarService overlay.
- **`PRODUCT_IS_AUTOMOTIVE := true` must be the first line of the product file.** The device makefiles test it, a product file is read before what it inherits, and inherited files are read in alphabetical order of their paths, so `device/...` is read before `packages/services/Car/...`, where AOSP sets it.
- **`TARGET_NO_TELEPHONY := true`** (in `aosp_car.mk`) is needed to build: otherwise `car_product.mk` copies AOSP's sample APN list whenever `LINEAGE_BUILD` is empty, and Kati stops with `overriding commands for target .../product/etc/apns-conf.xml` (LineageOS's `apns-conf.xml` module installs to the same path).
- **An overlay for CarService must name `android:targetName="CarServiceCustomization"`.** LineageOS's own `CarServiceOverlay` does not and stays in `STATE_NO_IDMAP` (`cmd overlay dump`), so AOSP's demo "user notice" dialog appeared at first boot. This project's overlay is `device/local/products/rro/CarServiceOverlayLocal` (package `com.android.car.resources.vendor`).
- CarService uses ordinary ("legacy") audio routing here, and the car Settings app crashes on its Sound screen with `IllegalStateException: Non legacy routing is required` (`AudioRouteController` has no check). The fix would be `audioUseDynamicRouting` plus a `car_audio_configuration.xml` with a `TYPE_BUILTIN_SPEAKER` device, which `CarAudioZonesHelperImpl` accepts; not tried.
- The system user is headless: the screen belongs to user 10 ("Driver"). Use `am start --user 10 ...` and `cmd overlay list --user 10`; `adb shell` itself runs in user 0.
- Soong analysis and Kati for a car product take about 4 minutes, the first car build 47 minutes with `BUILD_JOBS=8`, a rebuild after a makefile change about 10 minutes.
- `install_project_device` now copies every device directory of this project into the tree, because `tm1709_car` includes `tm1709`.

### Image and VM

- `m diskimage-vda` (defined in `device/virt/virt-common/build/tasks/01-diskimage.mk`) produces a complete 13 GiB A/B disk image with GRUB. This replaces the LineageOS wiki's installer-and-Recovery flow. The installer `.img` (`m espimage-install`) remains the fallback; the ISO targets exist only for LineageOS products.
- The guest expects the system disk as `vda` and the whole of `vdb` as userdata, which Android formats on first boot.
- `vm-run.sh` also exposes a QMP socket, an Android shell console socket (first virtio console) and a logcat file (second virtio console, crash reports only) in `$VM_DIR`.
- `vm-run.sh` pins every PCI address (GPU at `00:01.0`, the rest from `00:04.0`), and defaults to the SDL window with `xres`/`yres` from `VM_RES`. Both are there for reasons listed below; do not simplify them away.

## Things that have already gone wrong

- **Unix socket paths must be under 108 bytes.** `VM_DIR` has to be a short path; QEMU refuses to start otherwise.
- **`--headless` with GPU acceleration segfaults on exit** inside the host's Mesa (QEMU 11.1.2, Mesa 26.2.4). Verify boots in the windowed mode, which exits cleanly.
- **The guest's SELinux policy finds the GPU by PCI address** (`device/virt/virtio-common/sepolicy/vendor/genfs_contexts`: `00:01.0` for libvirt QEMU on x86_64, also `00:02.0`, `00:03.0`, and `00:1e.0` for a passed-through Intel GPU). With the virtio GPU at `00:04.0`, Mesa was denied reading the device's `uevent` file in sysfs, could not identify the GPU and silently fell back to llvmpipe; SystemUI and Launcher3 then crashed in a loop in an `llvmpipe-N` thread, with `sys.boot_completed=1` and a black screen. The denials are in the kernel log (`serial.log`), not in the short logcat buffer. The notebook's Intel GPU is at `00:02.0`, which is on the list.
- **QEMU's GTK window makes Android boot at 640x480.** GTK reports the window size to the guest as the preferred screen mode, and the window shrinks to QEMU's 640x480 placeholder while the guest kernel takes over the display. SDL reports only user resizes, so the device's `xres`/`yres` (`VM_RES`) hold. With GTK the size has to be set in GRUB (Settings → Display resolution, which adds `virtio_gpu.force_resolution=`).
- **`qmp.py screenshot` fails with `no surface` once Android draws with the GPU**, and `qmp.py powerdown` only presses the power button (Android turns the screen off). Use `adb exec-out screencap -p` and `adb shell reboot -p`.
- **`adb root` does nothing in the AOSP product** (LineageOS's `adbd` asks the missing `adbroot_service`). Use `adb shell su 0 COMMAND`. adb needs no authorization there.
- **The Android build needs `BUILD_JOBS=8` on this machine** (64 GB RAM, 24 threads, 512 MB swap). At the default parallelism (26 local jobs) the build ran out of memory at 79% on 2026-11-14: a dozen 4 GB JVMs (R8, kotlinc) next to siso's own 17 GB, load average above 200, the OOM killer hit kotlinc, and Claude Code's background tasks were stopped as well. With 8 jobs 25-29 GB stayed free. The kernel stage is fine without the limit. A stopped build resumes where it was.
- **The tool shell is zsh**, which does not word-split unquoted variables. Use arrays when composing commands for the Bash tool. The scripts themselves are bash.
- **Unauthenticated GitHub API calls are limited to 60 per hour per IP.** Roomservice uses that API; read upstream files through `raw.githubusercontent.com` or `codeload.github.com` instead of the API.
- **The connection is about 4-5 MiB/s.** Large downloads take hours; plan around that.
- **An interrupted sync silently turns into a full-history download.** `repo` (v2.73) keeps `--depth=1` only for projects that are new or already shallow. A failed attempt leaves empty project directories behind, and the next attempt then fetches those projects with their whole history (the prebuilt toolchains alone are hundreds of GB). `sync.sh` now runs `scripts/reset-unfetched.py --apply` before every attempt, which removes never-finished project directories so they count as new again. To check a running sync, look for `--depth=1` in `docker top aosp-sync -eo args | grep 'git fetch'`.
- **`OUT_DIR` must not be set for the build.** Android 17 builds with siso by default, and siso takes its configuration directory relative to the source tree. With an absolute `OUT_DIR` the build stops after about five minutes with `failed to load @config//main.star: open main.star: no such file or directory`. `env.sh` therefore unsets `OUT_DIR` inside the container, and the NVMe directory is bind-mounted over `$AOSP_SRC/out`. `SOONG_NINJA=ninja` (classic ninja) is the untried alternative; it would have to be added to the `-e` list in `container.sh`.
- **LineageOS's own `aosp_virtio_x86_64` product does not build in this tree** (as synced on 2026-11-14). The tree only keeps LineageOS products working; an AOSP product misses things that `vendor/lineage/config/common.mk` and `BoardConfigLineage.mk` provide. Five failures appeared. The first three and the fifth come within the first three minutes and are fixed in `device/local/products/aosp_in_lineage_tree.mk`, which this project's AOSP products (`aosp_vm_x86_64`, `aosp_tm1709`) inherit; the fourth came at 86% of the build and is fixed by how `env.sh` hides the kernel source:
  1. Soong: `module "prebuilt_libprotobuf-cpp-full-21.12-vendorcompat" already defined`. Fix: the same `PRODUCT_SOURCE_ROOT_DIRS` exclusions as LineageOS products.
  2. Soong: `vendor/lineage/build/soong/Android.bp ... unknown variable '$(KERNEL_BUILD_OUT_PREFIX)'`. Fix: define the `lineageVarsPlugin` Soong variables (empty).
  3. Kati: `Missing compilation artifacts ... org.lineageos.platform.odex`. `media_system.mk` lists `org.lineageos.platform` as a system server jar for every product, and the framework fork needs it at run time. Fix: add `org.lineageos.platform`, `org.lineageos.platform-res` and `LineageSettingsProvider`. The `org.lineageos.*` feature declarations are left out on purpose: they start LineageOS's system services, whose SELinux rules (`device/lineage/sepolicy`) are included only when `LINEAGE_BUILD` is set.

  4. Ninja, at 86%: the `build-manifest.xml` step (`repo manifest -r`) fails with `No such file or directory: '.../kernel/virt/virtio'` when the kernel source directory has been moved out of the tree. Fix: keep the directory and hide only its `Makefile`.
  5. Kati, once the directory is present: `vendor/lineage/build/tasks/kernel.mk:812: error: overriding commands for target '.../kernel'`. Fix: `TARGET_NO_KERNEL_OVERRIDE := true`, as LineageOS's own GSI and Cuttlefish products do.

  Further settings that only AOSP products lack belong in that file. The product boots without LineageOS's services: the framework and SystemUI only log failed lookups of `lineagehardware` and `lineageglobalactions`.
- **The notebook's USB card reader returns wrong data under concurrent reads. That made every restart fail, and the setting below only makes it rare** (found on 2026-11-15. With the setting, three boots completed: two clean, and one without Wi-Fi, because garbage had been read for part of `libcrypto.so` in the `com.android.hardware.wpa_supplicant` APEX and `wpa_supplicant` crashed at each of 185 starts. A boot that completes is therefore not proof of a good boot: run `scripts/notebook-check.py ADDRESS`. An unreachable notebook after a restart may simply be up without Wi-Fi; ask what is on its screen. First boot takes about 6 minutes, later ones about 2).
  - The reader (`14cd:1212`, USB 2.00) reports success but returns garbage (512-byte packets filled with one repeated 16-bit value) or 120 KiB from 64 KiB before the requested address, when several sequential streams are read at once with 120 KiB transfers. A single stream never fails, which is why the full card test on the PC passed (memory note `sdcard-32gb-verified`; do not test the card again). Writes were never found damaged.
  - Why only the first boot worked: the APEX modules unpacked to `/data/apex/decompressed` are mounted through dm-verity with `restart_on_corruption` (`dmctl table com.android.art`), so a bad read inside them restarts the machine at once. This is inferred, the restart was never caught in a log; in this kernel (`dm-verity-target.c`) a data block that fails is first re-read once (`verity_recheck`), a hash tree block is not. On the first boot they are served from the page cache; later boots read them from the card. The system partitions have no verity: there a bad read stays in the page cache for the whole boot and crashes whatever uses the file (SystemUI at every start on 2026-11-15). Compare `sha256sum` on the device with the file in `out/target/product/<device>/` before blaming the software for a crash.
  - Mitigation, not a fix: `BOARD_KERNEL_CMDLINE += usb-storage.quirks=14cd:1212:m` in `device/xiaomi/tm1709/BoardConfig.mk` (at most 32 KiB per transfer). Check on the device: `/sys/block/sda/queue/max_sectors_kb` is 32. The read tests below find nothing wrong with it, but one real boot in three did; do not call a new setting a fix because a synthetic test passes. The real fix is another reader. A software defence would be AVB/dm-verity on the system partitions (the device trees have none; `verity_recheck` would then re-read a bad block), not tried.
  - `scripts/notebook-check.py ADDRESS [--restarts N]` (host) compares every file of the system partitions and every file inside the mounted APEX modules with the build output, and reads the kernel log and the crash buffer. The APEX contents need their own list: apexd mounts each module through a loop device with direct I/O, so the mounted file system has its own page cache and hashing the `.apex` file says nothing about what processes use. With `--restarts` the script runs `adb reboot` itself, so the user runs it (the restart mode was tested in the VM only).
  - How it was measured, for the next reader or setting: `~/aosp/logs/tm1709-car-first-boot-2026-11-15/tools/`. `evict` (static C, `posix_fadvise DONTNEED`) drops chosen files from the page cache without disturbing the running system, `stormtest.sh 8 0` reads all image files with 8 readers against `image-files.sha256` (made from the build output). 2.09 GiB per pass: 2 damaged files in 3 passes by default, 13 in 3 with `echo bfq > /sys/block/sda/queue/scheduler` (use it to provoke the fault), none in 5 with 32 KiB. `bootstorm.sh 10` adds 4 readers on the files inside the mounted APEX modules (`apex-files.sha256`, made by `apex-manifest.py`) and a writer: none wrong in 10 passes with 32 KiB. A crash report (`/data/tombstones`) shows the fault directly: "memory near rip" full of one repeated 16-bit value, changing at a 512-byte boundary. `dd iflag=direct` bypasses the cache on the system partitions but not on `/data` (file encryption falls back to cached reads).
  - To see a failing boot: the notebook image keeps the kernel log and logcat of its last three boots in `/cache/bootlog/boot-N` (`device/xiaomi/tm1709/configs/bootlog`, a service in the `su` domain, userdebug only; logging stops two minutes after boot completes). The user runs `sudo scripts/card-check.py IMAGE /dev/sdX` on the PC; it extracts them to `~/aosp/logs/card-check-*/bootlog/`. No new `boot-N` means the boot failed before `post-fs`. A verity restart is immediate, so its message may not reach the log: the kernel log then just stops.
  - `/data` is encrypted (key in `/metadata`) and cannot be read on the PC. The reader does not support discard, so the `discard` mount options do nothing.
- **Check which image went onto the card** before testing on the notebook: `journalctl -t sudo | grep card-write` shows the path, and `getprop ro.product.name` the product (`aosp_tm1709` or `aosp_tm1709_car`).
- **Do not edit `scripts/sync.sh` (or any container-side script) while its container is running.** Bash reads a script as it executes it, and the project directory is bind-mounted into the container.

## Decision points during the Android build

Configuration errors appear in the first 10-15 minutes, before the long compile.

| Symptom | Response |
|---|---|
| `NO KERNEL` or `overriding commands for target .../kernel` from `vendor/lineage/build/tasks/kernel.mk` | The product does not inherit `device/local/products/aosp_in_lineage_tree.mk` (which sets `TARGET_NO_KERNEL_OVERRIDE := true`) |
| Out of memory, or the machine becomes unresponsive | `docker stop -t 90 aosp-build`, then re-run with `BUILD_JOBS=8` |
| Mesa rejects meson (needs 1.4 or newer; the image has 1.3.2) | Install a newer meson in the image with pip |
| Other AOSP-product-only failures after a few fix attempts | `PRODUCT_PREFIX=lineage`, and tell the user |

A VM build that resumes with nothing to compile still takes about 10 minutes (analysis, then the images).

## Documentation

`docs/lineageos-x86_64-qemu.md` was rewritten on 2026-11-14, after the VM booted: the procedure that worked with the commands under each script, the five AOSP-product fixes, how the GPU address problem was diagnosed, measured times and sizes, and what is still untested. `README.md` stays the short guide; keep its Status tables current.
