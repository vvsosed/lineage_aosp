# Android 17 (AOSP product) in QEMU

Scripts to build an AOSP-flavoured Android 17 from the LineageOS source tree and run it in stock QEMU as a PC-style VM (UEFI → GRUB → kernel → Android) on virtio hardware.

- **Product:** `aosp_vm_x86_64`, defined in this project (`device/local/products/`). It is LineageOS's `aosp_virtio_x86_64` product (device tree `virtio_x86_64`, branch `lineage-24.0`) plus the few settings and packages that an AOSP product lacks in the LineageOS tree (listed in `device/local/products/aosp_in_lineage_tree.mk`); upstream's product does not build without them.
- **What "AOSP" means here:** the apps and product configuration are stock AOSP, without LineageOS's apps, branding or updater. The platform repositories are still LineageOS's forks of AOSP, and their framework needs LineageOS's platform library and settings provider, so those two are included.
- **No prebuilt images exist.** You build it; expect a download of tens of GB and a build of several hours.
- **It works:** built and booted on 2026-11-14 (table below).

## Status (2026-11-14)

| Step | State on this machine |
|---|---|
| Build container image | Done and checked |
| QEMU launcher | Done and checked with the built image, in the default (SDL) window, in the GTK window and with `--card`; `--headless` and `--no-gl` have not been run with a built image |
| Source sync | Done on 2026-11-14: 1,239 projects, `.repo` is 35 GB. It needed two restarts: after a network outage, and after the first restart turned out to fetch full histories (fixed in `sync.sh`) |
| Kernel stage | Done on 2026-11-14 in 13 minutes: kernel 6.18.32 and 112 modules in `device/virt/kernel-virtio/6.18/x86_64/`. The first attempt stopped after 5 minutes because of the output directory (see "Where the build output goes") |
| Android build | Done on 2026-11-14: `disk-vda.img` (13 GiB) from 171,409 build steps, about 3 h 20 min of building in three runs. The first run used the default parallelism and ran out of memory at 79% after 2 h 18 min; the rest ran with `BUILD_JOBS=8` (50 and 10 minutes). Five problems that only AOSP products have in this tree stopped earlier starts; all are fixed in `device/local/products/aosp_in_lineage_tree.mk` and `scripts/env.sh` |
| VM boot, adb | Done on 2026-11-14. First boot takes 3.5 minutes (it formats userdata and unpacks the system modules), later boots 25-35 seconds. Android 17 (SDK 37) with kernel 6.18.32 shows the lock screen and launcher at 1280x800, drawn by the host GPU; adb, Settings and the network work. `ro.product.name` is `aosp_vm_x86_64` and there is no LineageOS version |

This table is updated as steps complete.

### Second target: Xiaomi Mi Laptop 15.6 (TM1709), booted from an SD card

Built on top of the VM build: the same source tree, a notebook device configuration (`device/xiaomi/tm1709/`), the compact 5 GB disk layout, and one SD card that holds Android and its user data. The notebook's internal disks are left out of the kernel on purpose. The image is built and boots in the VM; it has not been started on the notebook yet.

| Piece | State |
|---|---|
| Hardware inventory (`docs/hardware/tm1709/`) | Collected on the notebook |
| `scripts/card-write.sh` | Tested with image files and with the refusal cases, and used on the real 32 GB card on 2026-11-14 (the notebook boots from it, `userdata` is partition 12, 25 GiB) |
| Kernel (`device/xiaomi/tm1709/configs/kernel/tm1709.config`) | Built on 2026-11-14 in 12 minutes: kernel 6.18.32 and 117 modules in `device/virt/kernel-virtio/6.18-tm1709/x86_64/`. Every notebook option is in the built configuration (NVMe and SATA are off). Runs on the notebook; the internal disks have no driver, as intended |
| Android image (product `aosp_tm1709`: compact layout, own fstab, GRUB entries, SELinux labels) | Built on 2026-11-14: `~/aosp/out/target/product/tm1709/disk-vda.img`, 5 GiB, 11 minutes after the VM build (the compiled code is shared) |
| Firmware files (`scripts/notebook-firmware.sh`) | In the image under `/vendor/firmware`: Wi-Fi, Bluetooth, Ethernet, graphics |
| Test in the VM (`scripts/vm-run.sh --card FILE`) | Done on 2026-11-14: the image boots from an emulated USB card reader (first boot about 2 minutes), `/data` is the card's own `userdata` partition (23 GB of a 29 GB card image), and Settings opens. This used the menu entry for the VM's GPU. The notebook's entry was checked as far as the VM allows: GRUB loads the kernel with the Intel settings and Android loads the `i915` driver |
| First boot on the notebook | Done on 2026-11-14 from the card in a USB reader, with the "Intel graphics" entry. The first boot took 4 min 38 s, about 3 minutes of it unpacking system modules onto the card (once). `/data` is 24 GB. Checked over adb on Wi-Fi; the logs are in `~/aosp/logs/tm1709-first-boot-2026-11-14/` |

Hardware on the notebook, as checked over adb on 2026-11-14 (first boot, image of 2026-11-14):

| Hardware | State |
|---|---|
| Screen | Works: 1920x1080 at 60 Hz, drawn by the GPU (`GLES: Intel, Mesa Intel(R) UHD Graphics 620 (KBL GT2)`) |
| Keyboard, touchpad | Work (used to set up Wi-Fi). Android also sees the lid switch and the power button |
| Wi-Fi | Works: connected, adb runs over it. The kernel logs `firmware failed to leave lps state` again and again (64 times in 15 minutes), a power-saving problem of the `rtw88` driver. Not fixed |
| Wired network | Driver and firmware loaded, `eth0` exists. Not tested with a cable |
| Bluetooth | Firmware loaded, Android reports Bluetooth on. No device paired yet |
| Sound | Android opens the ALC256 playback device without errors. Not confirmed by ear; microphone not tested |
| Battery | Not working: Android shows made-up values (85 %). The kernel has the real ones (`BAT1`), but SELinux stops Android's battery service from reading them |
| Screen brightness | Not working: Android has no backlight control, the screen stays at full brightness |
| Webcam | Not working: the kernel has it (`/dev/video0`), Android has no camera service for it, and the Camera app crashes |
| Built-in card slot | Not tested; this boot was from the USB reader |
| Restart | Works, but not every boot is a good one with this card reader. Before 2026-11-15 a restart always ended in a restart loop and only the first boot after writing the card succeeded. With the card reader setting of the next row all three boots since then completed (about 2 minutes each). Two were clean: no errors in the kernel log and every file as in the build. One came up without Wi-Fi: the reader had delivered garbage for a part of `libcrypto.so` in the Wi-Fi module, and `wpa_supplicant` crashed at each of its 185 starts until the notebook was switched off and on. `scripts/notebook-check.py ADDRESS` checks the boot that is running; with `--restarts N` it also restarts the notebook N times and checks each boot. The image keeps the kernel log and logcat of its last three boots on the card's `cache` partition, which is not encrypted; `scripts/card-check.py` extracts them on this PC |
| Reading the card (USB reader `14cd:1212`, USB 2.0) | **The reader is faulty, and the setting below only makes the fault rare.** It returns wrong data, without reporting an error, when several files are read at the same time with its normal transfers of up to 120 KiB: whole 512-byte packets filled with one repeated value, or 120 KiB taken from 64 KiB before the address asked for. One stream of reads never failed (about 12 GiB), and neither did writes (900 MiB read back). Measured on 2026-11-15 with eight readers over all 3,519 image files (2.09 GiB per pass): 2 damaged files in 3 passes, 13 in 3 passes with the BFQ scheduler, none in 5 passes once transfers were limited to 32 KiB. The image therefore sets `usb-storage.quirks=14cd:1212:m` (at most 32 KiB per transfer; that test ran about 20 % slower). With it a second test closer to a boot (12 readers, including the files inside the mounted system modules, and a writer; 2.5 GiB per pass) found nothing wrong in 10 passes, and yet one of the first three boots read garbage of the same kind (see Restart). Android does not notice such a read: the system partitions are not verified, so the damaged copy stays in memory until the next boot and whatever uses the file crashes. The restart loop most likely came from the one place that is verified, the system modules that Android unpacks to `/data` at first boot (the kernel restarts the machine when their checksums do not match, and only later boots read them from the card); the restart itself was never caught in a log. The real fix is another card reader. The card and the reader passed a full write and read-back test on the PC, which reads one stream. Logs and the test scripts: `~/aosp/logs/tm1709-car-first-boot-2026-11-15/` |
| Sleep, closing the lid | Not tested |

Also seen on the notebook, and expected in the VM too because it is the same Settings app: Settings crashes when Display or Safety & emergency is opened, and on the screens that hold LineageOS's "charging sounds" and "battery light" items. LineageOS's Settings expects the LineageParts app, which the AOSP product leaves out.

Steps for the notebook, after the VM steps 1-3 have run once:

```bash
# Build
AOSP_DEVICE=tm1709 scripts/container.sh -d aosp-kernel scripts/build-kernel.sh
AOSP_DEVICE=tm1709 BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh

# Test in the VM from an emulated USB card reader.
# In GRUB choose the first entry within 10 seconds; the default entry is for the notebook.
scripts/card-write.sh ~/aosp/out/target/product/tm1709/disk-vda.img ~/aosp/vm/card-tm1709.img --size 29G
scripts/vm-run.sh --card ~/aosp/vm/card-tm1709.img

# Write the SD card. This ERASES the card.
lsblk -o NAME,TRAN,SIZE,RM,MODEL                    # find the card's device name, for example sdc
scripts/card-write.sh ~/aosp/out/target/product/tm1709/disk-vda.img /dev/sdX --check   # checks only
sudo scripts/card-write.sh ~/aosp/out/target/product/tm1709/disk-vda.img /dev/sdX
sudo scripts/card-check.py ~/aosp/out/target/product/tm1709/disk-vda.img /dev/sdX   # reads only: is the card still what was written?

# On the running notebook: was this boot read correctly from the card? (ADDRESS from Settings -> About)
scripts/notebook-check.py ADDRESS                   # --restarts N also restarts it N times and checks each boot
```

On the notebook: Secure Boot has to be off (GRUB is not signed), and the card is chosen in the firmware's boot menu. GRUB then starts "Android 17 ... (Mi Laptop, Intel graphics)" after 10 seconds. "(Mi Laptop, software rendering)" is the fallback if the picture is wrong.

### Android Automotive, for the VM and for the notebook

The same two targets with AOSP's car product in place of the PC one: CarService and the `android.car` APIs, the car launcher, system UI, Settings and apps, and a simulated vehicle (AOSP's reference Vehicle HAL: speed, gear, fuel level and so on are made-up values, nothing is connected to a real car). Android starts as the user "Driver" (user 10); user 0 is a system user without a screen, as on every Android Automotive device.

Each is a device of its own, so its build output and VM disks sit next to the PC build's and nothing is overwritten:

| Target | `AOSP_DEVICE` | Product | Image | VM disks |
|---|---|---|---|---|
| VM | `virtio_x86_64_car` | `aosp_virtio_x86_64_car` | `~/aosp/out/target/product/virtio_x86_64_car/disk-vda.img` (13 GiB) | `~/aosp/vm-car` |
| Notebook | `tm1709_car` | `aosp_tm1709_car` | `~/aosp/out/target/product/tm1709_car/disk-vda.img` (5 GiB) | on the card |

| Piece | State (2026-11-15) |
|---|---|
| VM image | Built: 47 minutes after the PC builds (29,165 steps), later rebuilds 10 minutes |
| VM boot | Done: the car launcher shows at 1280x800, drawn by the host GPU. Checked over adb: the feature `android.hardware.type.automotive`, `car_service`, `android.car` on the boot classpath, the Vehicle, audio control and radio HALs, and vehicle properties read through CarService (speed 0, gear "park"). The first boot took 7 to 11 minutes while a build was running at the same time |
| Notebook image | Built: 12 minutes after the VM image (the compiled code is shared). Rebuilt on 2026-11-15 with the boot log service and the card reader setting (5 minutes); the PC image `tm1709/disk-vda.img` has not been rebuilt and has neither yet |
| Notebook image in the VM (`--card`) | Done: boots in 2-3.5 minutes from an emulated card reader with the same checks passing; `/data` is the card's own partition (23 GB). A restart works (41 s), and the boot logs of both boots can be read back with `card-check.py`, also after a power cut |
| Notebook image on the notebook | First boot done on 2026-11-15 (6 minutes): the car launcher is on screen for the user "Driver", drawn by the Intel GPU, with `android.hardware.type.automotive`, `car_service` and the vehicle properties present. Three later boots completed, one of them without Wi-Fi because of a damaged read from the card; see the notebook's hardware table above |

```bash
# VM
AOSP_DEVICE=virtio_x86_64_car BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh
AOSP_DEVICE=virtio_x86_64_car scripts/vm-create.sh
AOSP_DEVICE=virtio_x86_64_car scripts/vm-run.sh        # only one VM at a time: both use port 5555
adb connect localhost:5555

# Notebook
AOSP_DEVICE=tm1709_car BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh
scripts/card-write.sh ~/aosp/out/target/product/tm1709_car/disk-vda.img /dev/sdX --check
sudo scripts/card-write.sh ~/aosp/out/target/product/tm1709_car/disk-vda.img /dev/sdX   # ERASES the card
```

There is no kernel stage for these devices: they use the kernel built for `virtio_x86_64` and `tm1709`.

To see that the car APIs are there:

```bash
adb shell pm list features | grep automotive          # feature:android.hardware.type.automotive
adb shell service check car_service                   # Service car_service: found
adb shell cmd car_service get-property-value 0x11400400   # gear, from the simulated vehicle
```

Known problems of the Automotive builds:

- **Settings → Sound crashes.** The car Settings app asks CarService for the audio output of the "audio zone", which CarService only answers with car-style audio routing switched on. These builds use Android's ordinary routing to the sound card. CarService does accept a car audio configuration that routes to a built-in speaker, which would be the fix; that has not been tried.
- **The notebook's hardware state is the same as in the PC build** (table above): battery level, screen brightness and the webcam do not work yet.
- **Radio shows made-up stations** (AOSP's reference radio HAL), and Maps is an empty placeholder: AOSP has no maps app.
- Userdebug builds include AOSP's car test apps (KitchenSink and others).

## Requirements

- x86_64 Linux host with KVM (`/dev/kvm`), a CPU with SSE 4.2
- Docker (your user in the `docker` group), QEMU, OVMF (`edk2-ovmf`), `adb`
- 64 GB RAM. That is not enough for the default build parallelism on a 24-thread CPU; build with `BUILD_JOBS=8`
- Disk: roughly 150-200 GB for the source; the build output is 133 GB after the VM build, 177 GB with the notebook build added, and about 30 GB more with the two Android Automotive builds

Nothing needs `sudo` if those are in place.

## Layout

Paths are set in `scripts/env.sh` and can be overridden from the environment.

| What | Default path |
|---|---|
| Source tree | `/media/SosedData2/aosp/lineage-24.0` |
| Build output (`AOSP_OUT`) | `~/aosp/out`; inside the container it is also mounted at `out` in the source tree |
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
scripts/reset-unfetched.py --src /media/SosedData2/aosp/lineage-24.0 --list /tmp/repo-list.txt
```

### Where the build output goes

The build writes to the standard `out` directory inside the source tree. In the container that directory is a mount of `~/aosp/out`, so the data is on the NVMe disk while the source stays on the HDD. Do not set `OUT_DIR`: with an absolute output path, Android 17's build executor (siso) stops within minutes with `failed to load @config//main.star`. On the host, `out` in the source tree is an empty directory.

### Why the build has two stages

Only `lineage_*` products can build the kernel inline. The AOSP product takes a prebuilt kernel from `device/virt/kernel-virtio/`, and no public prebuilt exists. So:

1. `build-kernel.sh` selects the LineageOS product, runs `m prebuilt-kernel-repo`, and copies the result into `device/virt/kernel-virtio/`.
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
  scripts/qmp.py powerdown             # presses the power button: Android turns the screen off or on
  scripts/qmp.py quit                  # stops QEMU at once, like pulling the plug
  ```

To start over with a fresh VM, run `scripts/vm-create.sh --force`. This wipes the system disk, userdata and UEFI variables.

## Known issues

- **`--headless` with GPU acceleration crashes on exit.** On this host (QEMU 11.1.2, Mesa 26.2.4) QEMU segfaults inside Mesa while exiting (seen in the dry run without Android). Shut the guest down first with `adb shell reboot -p`, or add `--no-gl`. The windowed modes exit cleanly.
- **The GPU must sit at PCI address `00:01.0`.** The guest's SELinux policy identifies the GPU by its PCI address. At any other address Android silently falls back to software rendering, and SystemUI and the launcher then crash in a loop behind a black screen, although `sys.boot_completed` is 1. `vm-run.sh` pins all PCI addresses for this reason; a device added after `--` should be given an `addr=` of `0b.0` or higher.
- **SurfaceFlinger aborts once at every boot** ("couldn't find an OpenGL ES implementation") and is restarted. It starts before the device's GPU detection has run. This costs a second or two and is not specific to the AOSP product.
- **Settings shows "LineageOS version: Unknown".** The Settings app is LineageOS's fork; the AOSP product has no LineageOS version.
- **SELinux denials for `lineagehardware` and `lineageglobalactions`** appear in the log: LineageOS's framework and SystemUI look for LineageOS services that this product does not start. Nothing depends on them here.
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
| `scripts/reset-unfetched.py` | Called by `sync.sh`: makes never-finished repositories new again so they are fetched without history; a dry run reports sync progress |
| `scripts/build-kernel.sh` | Stage 1: prebuilt kernel |
| `scripts/build-aosp.sh` | Stage 2: Android disk image |
| `scripts/vm-create.sh` | Creates the VM disks |
| `scripts/vm-run.sh` | Starts QEMU |
| `scripts/qmp.py` | Screenshots, key presses, power control |
| `device/local/products/` | This project's AOSP product for the VM and the settings shared by its AOSP products; copied into the source tree by the build scripts |
| `scripts/card-write.sh` | Notebook: writes the disk image to an SD card (or a test file) and adds the `userdata` partition |
| `scripts/card-check.py` | Notebook: compares a card (or a test file) with the image it was written from, partition by partition, copies the small partitions Android writes to, and extracts the boot logs. Reads only |
| `scripts/notebook-check.py` | Notebook: checks the running Android over adb: card reader setting, kernel log, crashes, and every system file and every file inside the mounted modules against the build output. Can restart the notebook N times and check each boot |
| `device/xiaomi/tm1709/configs/bootlog/` | Notebook: service that keeps the kernel log and logcat of the last three boots in `/cache/bootlog` |
| `scripts/notebook-firmware.sh` | Notebook: copies the Bluetooth and graphics firmware from this PC into the device configuration |
| `device/xiaomi/tm1709/` | Notebook: device configuration, layered on LineageOS's `virtio_x86_64` device; copied into the source tree by the build scripts |
| `device/local/products/aosp_car.mk` | Android Automotive: what both car products inherit in place of AOSP's PC/tablet base, with the reasons for each setting |
| `device/local/products/rro/` | Android Automotive: this project's CarService settings (no demo "user notice" at first start) |
| `device/local/virtio_x86_64_car/`, `device/xiaomi/tm1709_car/` | Android Automotive: the two car devices, each a thin layer over the PC device |
| `docs/hardware/tm1709/` | Notebook: hardware inventory and the script that collected it |
| `docs/lineageos-x86_64-qemu.md` | The procedure that worked, in detail: commands under each script, problems and their causes, measured times and sizes |

## Sources

- LineageOS wiki, "Building and installing for libvirt QEMU virtual machine": https://wiki.lineageos.org/libvirt-qemu
- Device trees (branch `lineage-24.0`): https://github.com/LineageOS/android_device_virt_virtio_x86_64, https://github.com/LineageOS/android_device_virt_virtio-common, https://github.com/LineageOS/android_device_virt_virt-common, https://github.com/LineageOS/android_device_mainline_common
- Community QEMU launcher for the same disk images: https://github.com/jqssun/android-lineage-qemu
