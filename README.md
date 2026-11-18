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

### Second target: Xiaomi Mi Laptop 15.6 (TM1709), booted from an SSD in its M.2 slot

Built on top of the VM build: the same source tree, a notebook device configuration (`device/xiaomi/tm1709/`), a disk layout with two slots (13 GiB), and one disk that holds Android and its user data: **since 2026-11-17 an SK hynix SC311 SATA SSD in the notebook's internal M.2 slot**. The kernel has the SATA driver and, on purpose, no NVMe driver. New builds are installed over adb.

From 2026-11-14 to 2026-11-17 the disk was a 32 GB microSD card in a USB reader. That reader needed several workarounds in the image; they were taken out on 2026-11-17, when the card was given up ("The SD card period" below). Rows of the tables that describe boots from the card are history.

| Piece | State |
|---|---|
| Hardware inventory (`docs/hardware/tm1709/`) | Collected on the notebook |
| `scripts/card-write.sh` | Tested with image files and with the refusal cases, used on the real 32 GB card on 2026-11-14, and with `--internal` on the SSD inside the notebook on 2026-11-17 (run by the user from a Manjaro live USB stick; `bootlog` is partition 12 and `userdata` partition 13, 106 GiB) |
| Kernel (`device/xiaomi/tm1709/configs/kernel/tm1709.config`) | Built on 2026-11-14 in 12 minutes: kernel 6.18.32 and 117 modules in `device/virt/kernel-virtio/6.18-tm1709/x86_64/`. Every notebook option is in the built configuration (NVMe and SATA are off). Runs on the notebook; the internal disks have no driver, as intended. **Rebuilt on the evening of 2026-11-16 with SATA (AHCI) built in**, for an SSD in the internal M.2 slot; NVMe stays off. That kernel runs on the notebook since 2026-11-17 |
| Android image (product `aosp_tm1709`: own fstab, GRUB entries, SELinux labels) | Built on 2026-11-14 with the single-slot layout: `~/aosp/out/target/product/tm1709/disk-vda.img`, 5 GiB, 11 minutes after the VM build (the compiled code is shared). Not rebuilt since; its next build has the two-slot layout, which so far was built and tried only as the Automotive product `aosp_tm1709_car` |
| Firmware files (`scripts/notebook-firmware.sh`) | In the image under `/vendor/firmware`: Wi-Fi, Bluetooth, Ethernet, graphics |
| Test in the VM (`scripts/vm-run.sh --card FILE`) | Done on 2026-11-14: the image boots from an emulated USB card reader (first boot about 2 minutes), `/data` is the card's own `userdata` partition (23 GB of a 29 GB card image), and Settings opens. This used the menu entry for the VM's GPU. The notebook's entry was checked as far as the VM allows: GRUB loads the kernel with the Intel settings and Android loads the `i915` driver |
| First boot on the notebook | Done on 2026-11-14 from the card in a USB reader, with the "Intel graphics" entry. The first boot took 4 min 38 s, about 3 minutes of it unpacking system modules onto the card (once). `/data` is 24 GB. Checked over adb on Wi-Fi; the logs are in `~/aosp/logs/tm1709-first-boot-2026-11-14/`. **From the SSD on 2026-11-17** (Automotive image): the screen was on 42.5 s after the kernel started; details in the table of the next section |

Hardware on the notebook, as checked over adb on 2026-11-14 (first boot, image of 2026-11-14):

| Hardware | State |
|---|---|
| Screen | Works: 1920x1080 at 60 Hz, drawn by the GPU (`GLES: Intel, Mesa Intel(R) UHD Graphics 620 (KBL GT2)`) |
| Keyboard, touchpad | Work (used to set up Wi-Fi). Android also sees the lid switch and the power button. **F9 on the built-in keyboard switches the touchpad off and on inside the notebook's embedded controller.** No key event reaches the operating system, the state survives restarts and holds in every system, and a switched-off touchpad is still detected without any error. That is what stopped the touchpad on 2026-11-17, in Android and in the Manjaro live system alike; F9 brought it back on 2026-11-18. To tell from the PC: `adb shell su 0 grep CUST0001 /proc/interrupts` stays at 1 while it is off and counts up at every touch when it is on |
| Wi-Fi | Works: connected, adb runs over it. **With the driver's defaults the chip (RTL8821CE, driver `rtw88`) stops answering its driver**: a known fault of this chip with the driver's "deep" power-save mode, which the driver's maintainers leave to a setting per machine. First the kernel logs `firmware failed to leave lps state` every two seconds without end; that began 6 to 84 minutes after the start in each of the six boots that were logged long enough (21 minutes on 2026-11-18). The network still works then. Hours later the kernel logs `failed to send h2c command` without end and nearly every packet is lost: on 2026-11-18, after ten hours of uptime, ping got no answer and adb commands took up to 15 s or timed out. Switching Wi-Fi off and on, or a restart, brings it back for a while. **The fix is `rtw88_core.disable_lps_deep=Y` on the kernel command line** (`device/xiaomi/tm1709/BoardConfig.mk`; in images built since 07:53 UTC on 2026-11-18; on the notebook since 08:43 UTC that day). Ordinary Wi-Fi power saving stays on. Check: `adb shell cat /sys/module/rtw88_core/parameters/disable_lps_deep` prints `Y`; `notebook-check.py` reports the setting and counts the driver's complaints. On an image without it, the same by hand until the next restart: as root `echo Y > /sys/module/rtw88_core/parameters/disable_lps_deep`, then Wi-Fi off and on (the chip reads the setting when it is switched on). That is how it was tried on the notebook on 2026-11-18, 48 seconds after the complaints had begun: no complaint in the 58 minutes after it, until the notebook was restarted into the build that has the setting (status table). Records and the scripts used: `~/aosp/logs/wifi-lps-2026-11-18/` |
| Wired network | Driver and firmware loaded, `eth0` exists. Not tested with a cable |
| Bluetooth | Firmware loaded, Android reports Bluetooth on. No device paired yet |
| Sound | Android opens the ALC256 playback device without errors. Not confirmed by ear; microphone not tested. **Settings → Sound opens in the car image built since 15:14 UTC on 2026-11-18** (media, alarm and ringer volume, and the ringtones; seen on the notebook, which runs that image since 15:42 UTC); in older images it closes Settings (Known problems of the Automotive builds). **Voice notes: LineageOS's Recorder app** (in the app list as Recorder; built into the car image since 18:13 UTC on 2026-11-18, which the notebook runs since 18:43 UTC that day; there since 17:44 UTC as an app installed over adb). A press of the microphone button records from the built-in microphone, the list button shows the recordings, and Play opens them in the music player's small preview. Files go to `Recordings/Sound records` on shared storage, as WAV by default (about 10 MB a minute; with "Record in high quality" switched off in the app's settings it records AAC in M4A files instead, not tried). Not yet recorded on the notebook itself |
| Battery | **Works in the car image built since 15:14 UTC on 2026-11-18** (on the notebook since 15:42 UTC that day): Android reports the kernel's values (95 %, not charging, on mains power, 16.8 V, Li-ion) and the top bar shows the level. Older images show made-up values (85 %, charging), for two reasons. The device family declares "no battery" and runs a stand-in battery service made for virtual machines, which reports those values whatever the machine has. And the policy kept the kernel's values (the battery `BAT1` and the mains adapter `ACAD` in `/sys/class/power_supply`) from any battery service. The new image runs Android's ordinary battery service and labels the two devices so that it may read them. The car interface shows no battery level of its own (a car has no such battery), so the image adds one to the top bar, left of the clock: the battery icon and a percentage, with a bolt on mains power. With real values Android also warns at a low level ("Turn on Battery Saver?") and shuts down at 0 %. In the VM, which has no battery, the service reports "no battery" and the bar shows nothing; a simulated battery (`adb shell cmd battery set level 37` and so on) appears in the bar. Not seen yet: a level that changes (the notebook stayed on mains power at its charge limit), the notebook on battery power, the low-battery notice on the notebook. The PC image `aosp_tm1709` has not been rebuilt |
| Power button | **In the car image built since 16:30 UTC on 2026-11-18 (on the notebook since 16:55 UTC that day): a press opens a menu with Power off and Restart, a second press while the menu is open turns the screen off, and a press on a dark screen turns it on.** Older images turn the screen off at a press and do not turn it on again at the next one. The button cannot be held: it is an ACPI button, whose driver reports the press and the release together however long it is held, so Android sees every press as a short one and its long press (the power menu on a phone) never happens. Two changes: the press behaviour and the menu that car builds show at once (`patches/frameworks/base/0005-...`, switched on by `config_shortPressOnPowerBehavior` 10 in the device's overlay), and the overlay value `config_supportLongPressPowerWhenNonInteractive`, without which LineageOS's code never wakes the screen from the power button. Tried in the VM, whose power button (`scripts/qmp.py powerdown`) is the same kind of ACPI button, and used on the notebook on 2026-11-18 (its boot log: menu, screen off, screen on without the menu, menu again, Restart; and a power off before that) |
| Screen brightness | **Works in the car image built since 12:44 UTC on 2026-11-18**: the slider sets the panel's backlight (`intel_backlight`), from 2,445 of 7,500 at its lowest position to 7,500. Until then the screen stayed at full brightness: Android's display service asks the graphics composer to set the backlight, and the composer was refused twice, by the SELinux policy at the directory `/sys/class/backlight` (`Could not open the backlight sysfs node (13)` in the boot's log) and by the owner of the backlight's files (root; the composer runs as `system`). The fix is two files of `device/xiaomi/tm1709/` (`sepolicy/vendor/hal_graphics_composer_default.te`, `configs/ueventd/ueventd.tm1709.rc`). Darker than the slider goes, or on an image without the fix: `adb shell su 0 sh -c "'echo 500 > /sys/class/backlight/intel_backlight/brightness'"` (1 to 7,500; the next move of the slider replaces it). **Two things came to light as soon as the backlight obeyed**, and an image of 12:44 UTC needs a hand for both (the notebook ran it for 85 minutes). (1) The screen dimmed 8 seconds after the last input: the family's screen timeout is `-1`, meant as "never", and Android reads it as its minimum of 10 seconds, after which the screen stays on in the dimmed state. On the notebook the stored setting was changed by hand to the largest value, which survives restarts and updates: `adb shell settings put --user 10 system screen_off_timeout 2147483647` (and `--user 0`). (2) Android's level 0 is panel value 1, an unlit screen, and the dimmed state of a slider near its bottom is level 0: the screen went black until the next input. A floor in the composer keeps level 0 at 504 of 7,500: `adb shell su 0 setprop vendor.hwc.drm.min_display_brightness 0.0015`, lost at a restart of that image. **Images built since 13:27 UTC on 2026-11-18 have both built in** (the timeout as the default of a new data partition, the floor as a property), and their slider goes down to 504 instead of 2,445; the notebook runs that build since 14:28 UTC (Status table). Not tried: the brightness keys of the keyboard. The PC image `aosp_tm1709` has not been rebuilt and is still without all of this |
| Webcam | Not working: the kernel has it (`/dev/video0`), Android has no camera service for it, and the Camera app crashes |
| Built-in card slot | Not tested |
| Restart | From the SSD: works. Two so far, the second one into a new build on 2026-11-18: reachable over adb 39 s after the restart command, clean check. From the SD card it was unreliable until the image of 2026-11-16 ("The SD card period" below) |
| Sleep, closing the lid | Not tested |

Also seen on the notebook, and expected in the VM too because it is the same Settings app: Settings crashes when Display or Safety & emergency is opened, and on the screens that hold LineageOS's "charging sounds" and "battery light" items. LineageOS's Settings expects the LineageParts app, which the AOSP product leaves out.

Steps for the notebook, after the VM steps 1-3 have run once:

```bash
# Build
AOSP_DEVICE=tm1709 scripts/container.sh -d aosp-kernel scripts/build-kernel.sh
AOSP_DEVICE=tm1709 BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh

# Test in the VM: a disk file of the SSD's size on the emulated SATA controller.
# In GRUB choose the first entry within 10 seconds; the default entry is for the notebook.
scripts/card-write.sh ~/aosp/out/target/product/tm1709/disk-vda.img ~/aosp/vm/disk-tm1709.img --size 119G
scripts/vm-run.sh --card ~/aosp/vm/disk-tm1709.img --sata

# Writing the SSD (once) and installing later builds over adb: the commands of the next section.

# On the running notebook: does every system file match the build? (ADDRESS from Settings -> About)
scripts/notebook-check.py ADDRESS                   # --restarts N also restarts it N times and checks each boot
```

On the notebook: Secure Boot has to be off (GRUB is not signed). The firmware starts the SSD by itself, and GRUB then starts "Android 17 ... (Mi Laptop, Intel graphics)" after 10 seconds. "(Mi Laptop, software rendering)" is the fallback if the picture is wrong.

#### An SSD in the internal M.2 slot; two slots and updates over adb

The card reader is the slow part of this setup (about 8 MB/s, on the notebook's USB 2.0 bus). Since the evening of 2026-11-16 the plan is an SK hynix SC311 (128 GB, M.2 2280, **SATA**) in the notebook's internal M.2 slot. A USB enclosure for NVMe SSDs, which was considered that afternoon, does not take a SATA SSD. Nothing in the image depends on where the disk is: Android finds its partitions by name on the disk that GRUB started it from. Built and tried in the VM on 2026-11-16, on an emulated SATA disk of the SSD's size. **On 2026-11-17 the SSD was written in the notebook and the notebook runs from it** (row "On the notebook" of the table below): the slot takes a SATA SSD, and the read speed is 369 MB/s where the card gave 8.

- **The notebook kernel has the SATA driver** (`CONFIG_ATA`, `CONFIG_SATA_AHCI`, built in; kernel stage of 18:54 UTC that day). It still has no NVMe driver, on purpose: an NVMe SSD in the slot stays invisible to Android.
- **The 2.5" hard disk is on the same SATA controller, and Android detaches it at every boot.** The service `tm1709-diskguard` removes every SATA disk that Android does not run from (`dmesg | grep tm1709-diskguard`), 6-9 s after the kernel starts. Nothing in the build would mount that disk anyway. In the VM a second SATA disk with known contents was detached in each of ten boots and was bit-identical afterwards. On the notebook, first boot from the SSD: `tm1709-diskguard: detached sda (ST1000LM048-2E71, 953869 MiB)` 7.6 s after the kernel started. Not tried: whether a detached disk comes back after suspend and resume.
- **Android is told which disk it was started from.** With two Android disks attached (the image on the SATA disk and the old single-slot card in the USB reader) the image built at 19:06 UTC took `super` and `metadata` from the SATA disk and `userdata` and `EFI` from the card: `/data` was the card's, and the card was written to. GRUB now passes `androidboot.boot_part_uuid`, the identifier of the `persist` partition on its own disk, and Android's init then links the partitions of that disk only. With it the same test used the SATA disk alone and left the card file bit-identical. Two disks written from the same image file have the same identifiers and cannot be told apart: do not attach two of those.
- **The first write is done once, with `card-write.sh`, and erases the SSD.** Either with the SSD in a USB adapter for M.2 SATA ("NGFF", B+M key), where it is a USB disk like the card; or as an internal SATA disk with `--internal`, in an M.2 slot of the PC that accepts SATA SSDs, or in the notebook itself started from a Linux live USB stick (the script needs `sfdisk`, `lsblk` and `dd`, and the 13 GiB image has to be readable there). `--internal` accepts SATA disks only, never NVMe, nothing larger than `--max-gb` (300 GiB) and nothing with a mounted partition; `--check` runs the checks without writing. On this PC only its refusals were tried, on the PC's own disks; the notebook's SSD was written with it on 2026-11-17, from a Manjaro live USB stick that had the script and the image on a second, ext4 stick.
- **The notebook's firmware starts the SSD by itself**, without its boot menu and without a boot entry made by hand (the user, 2026-11-17). The image has the standard loader path (`EFI/BOOT/BOOTX64.EFI`), which a firmware uses for a disk without a boot entry; the VM's firmware does the same from an empty variable store. Should a firmware not do it: `sudo efibootmgr --create --disk /dev/sdX --part 1 --label Android --loader '\EFI\BOOT\BOOTX64.EFI'` in the live system.
- **GRUB looks for its disk among the first three only (`hd0`-`hd2`), and with one USB stick plugged in the SSD was the third** (`BOOT_IMAGE=(hd2,gpt9)` on the kernel command line of the first boot; the hard disk and the stick were the other two). With two more disks attached at power-on, the SSD may be the fourth and GRUB will not find its partitions. Start the notebook without USB disks until that list is longer (it is in `device/virt/virt-common/bootmgr/grub/grub-boot.cfg` of the source tree).
- `notebook-check.py` says where the system disk is and reports any other internal disk that Android can still see.

**Since the evening of 2026-11-16 the notebook image has two slots (A/B)**, which is what this device family uses by default; the single-slot layout was chosen on 2026-11-14 for the 32 GB card. Every system partition exists twice. Android runs from one slot, its updater writes a new build into the other one while Android keeps running, and the next start boots the new slot with apps and user data as they were. The image is 13 GiB instead of 5 and fits the 32 GB card as well (about 17 GiB are left for user data).

```bash
# Build the disk image and the update package (6 minutes when little has changed)
AOSP_DEVICE=tm1709_car BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh diskimage-vda otapackage

# Once: write the SSD. This ERASES it. In a USB adapter for M.2 SATA it is a USB disk:
scripts/card-write.sh ~/aosp/out/target/product/tm1709_car/disk-vda.img /dev/sdX --check   # checks only
sudo scripts/card-write.sh ~/aosp/out/target/product/tm1709_car/disk-vda.img /dev/sdX
# ... or as a SATA disk inside the computer that the script runs on (M.2 slot of the PC,
# or the notebook started from a live USB stick): the same two commands with --internal

# The same in the VM: a disk file of the SSD's size on the emulated SATA controller
scripts/card-write.sh ~/aosp/out/target/product/tm1709_car/disk-vda.img FILE --size 119G
AOSP_DEVICE=tm1709_car VM_DIR=DIR scripts/vm-run.sh --card FILE --sata --headless

# From then on: a new build over the network, then the check of every file
scripts/notebook-update.py ADDRESS --reboot
scripts/notebook-check.py ADDRESS
```

| Piece | State (2026-11-16, all of it in the VM; from a 29 GiB disk file in the emulated USB reader unless the row says SATA) |
|---|---|
| Two-slot image | Built in 11.5 minutes (`disk-vda.img`, 13 GiB). First boot 41-65 s, restart 40 s, slot a; Google Maps in the map card; `notebook-check.py localhost` clean (3,529 + 1,187 files) |
| Update package | `scripts/build-aosp.sh otapackage`: `aosp_tm1709_car-ota.zip`, 1.0 GiB, 5.5 minutes. It is a complete build, not a difference to the one before |
| Update over adb | Done five times with `notebook-update.py`. Writing the other slot took 2.7 to 7.6 minutes (through the emulated reader; Android kept running), the restart into it about a minute, and Android's merge afterwards 40-60 s. A file and a setting made before the first update were there after each. After the third one, made from a build with a changed file, that file was the new one and `notebook-check.py` was clean against the new build. An update that is written and not yet started is replaced when the script runs again (tried) |
| A new slot that does not boot | Tried by resetting the VM 8 s into every boot of a freshly written slot: GRUB started it three times, then the old slot. Android came up there, dropped the half-installed update ("Detected rollback, cancelling unverified update") and had the user data unchanged. The next update went into the failed slot without further steps |
| Boot logs | The two-slot layout has no cache partition, where they were kept. `card-write.sh` now adds a `bootlog` partition (64 MiB) in front of `userdata`; the boot log service makes its file system and mounts it at `/mnt/vendor/bootlog`. `card-check.py` extracts the logs from it (tried on the disk file) |
| The image on an internal SATA disk | Image of 19:55 UTC (`ro.build.date` 18:57:34 UTC), 119 GiB disk file on the VM's SATA controller: first boot 41-66 s, restart 26 s, `userdata` 106 GiB, EFI mounted read-only, `notebook-check.py localhost` clean (3,531 + 1,187 files, system disk reported as SATA). Two updates over adb: written in 325 s and in 678 s (the second with a build running on the PC), restart into the new slot 55 s, merge 50-80 s, a file in `/data` kept |
| The hard disk's stand-in | A second SATA disk (2 GiB, ext4 with files, SHA-256 taken before): `tm1709-diskguard: detached sdb (...)` in every boot, the disk gone from `/sys/block`, the file identical after ten boots and two updates. Started from the USB reader instead, Android detached the SATA disk as well |
| Two Android disks attached (SATA disk and the old card in the USB reader) | Without the boot-disk parameter: `super`, `metadata`, `misc`, `persist` and `boot` from the SATA disk, `userdata`, `EFI`, `BIOS` and `firmware` from the card; Android ran on the card's data partition and changed the card file. The SATA disk's own data was there again once the card was removed. With `androidboot.boot_part_uuid` (image of 19:30 UTC and later): every partition from the SATA disk, the card file bit-identical after the boot; tried twice. The same image still boots from the USB reader (31 s, clean check) |
| An update that changes the boot menu | **Failed at first**: `New 'EFI' partition verification failed` (`kNewRootfsVerificationError`), the running slot untouched. Cause: the EFI partition was mounted read-write while the updater rewrote it, and the mounted FAT file system put its own free-space count back (2 bytes of the FSINFO sector differed from the package). The updates before it had the same EFI contents as the installed build and passed. With the partition remounted read-only the same package went in, and the restart used the new menu. `fstab.tm1709` mounts it read-only since the image of 19:55 UTC; **an older two-slot image needs `adb shell su 0 mount -o remount,ro /mnt/vendor/EFI` before such an update** |
| On the notebook | **Runs from the SSD since 2026-11-17** (image of 20:42 UTC on 2026-11-16, written by the user from a Manjaro live USB stick with `card-write.sh --internal`). The SK hynix SC311 (`HFS128G39TNF-N3A`, 119 GiB) is on the SATA controller `00:17.0`, link at 6.0 Gbps. First boot, slot a: screen on 42.5 s after the kernel started, `/data` 103 GiB, Intel UHD 620 through Mesa, Wi-Fi up. `init: Boot device pci0000:00/0000:00:17.0/ata3/... found via partition UUID`, every partition link on the SSD, EFI read-only, hard disk detached at 7.6 s. `notebook-check.py 192.168.1.84`: clean (3,531 + 1,187 files, no crash, nothing not responding); report in `~/aosp/logs/notebook-check-20261117-223319`. Reading 2 GiB from the SSD: 369 MB/s. **Not done there yet:** suspend and resume |
| First update over adb on the notebook (2026-11-18, to the build of the next row) | `notebook-update.py 192.168.1.84 --reboot`: the 1 GiB package copied over Wi-Fi in about 4 minutes, the other slot written in 197 s, Android reachable 39 s after the restart, slot b, merge finished after 40 s. `notebook-check.py 192.168.1.84`: clean (3,529 + 1,187 files, boot 3 of the disk, hard disk detached, Intel graphics, nothing not responding). The two map card cases, tried there for the first time: Home pressed on the home screen and Maps tapped in the list of all apps both left the map in the card. A first attempt that morning did not start, because the notebook's Wi-Fi had all but stopped after ten hours of uptime (Wi-Fi row of the hardware table); nothing was written by it. Reports and screenshots: `~/aosp/logs/notebook-update-2026-11-18/` |
| Build without the SD card workarounds (2026-11-17; `disk-vda.img` 21:26 UTC, update package 21:27 UTC, `ro.build.date` 21:16:14 UTC) | Built in 11 minutes. Tried in the VM as the notebook will get it: a disk file with the image the notebook runs (20:42 UTC on 2026-11-16) on the emulated SATA controller, then `notebook-update.py localhost --reboot`: written in 396 s, the new slot up 56 s after the restart, merge 70 s, a file and a setting made before were still there. In the new build: no `usb-storage.quirks` on the kernel command line, no reader guard, time-limit factor 2, shared storage mounted 0.6 s after its service was bound, nothing declared not responding, Google Maps in the map card, `notebook-check.py localhost` clean (3,529 + 1,187 files: two fewer, the guard's script and its start-up file). A restart: 44 s. A first boot from a fresh disk file written from the new image: 49 s, clean check. **A first version of this build, with compressed system modules, did not start as an update** ("The SD card period" below); it was never on the notebook. Reports: `~/aosp/logs/sd-hacks-removed-2026-11-17/` |
| Build with the Wi-Fi setting (2026-11-18; `disk-vda.img` 07:53 UTC, update package 07:54 UTC, `ro.build.date` Wed Nov 18 07:44:47 UTC 2026) | One more word on the kernel command line, `rtw88_core.disable_lps_deep=Y` (Wi-Fi row of the hardware table). Built in 10 minutes. Tried in the VM as the notebook would get it (a disk file written from the image the notebook runs, on the emulated SATA controller, `notebook-update.py localhost --reboot`): written in 549 s, the new slot up 66 s after the restart, merge 80 s, a file and a setting kept. The kernel log says `Loading module /vendor/lib/modules/rtw88_core.ko with args 'disable_lps_deep=Y'` (the VM loads the driver too, without the chip) and the parameter reads `Y`, where the build before it had `N`; `notebook-check.py localhost` clean (3,529 + 1,187 files). **On the notebook since 08:43 UTC on 2026-11-18** (`notebook-update.py 192.168.1.84 --reboot`: package copied in 268 s, written in 191 s, Android reachable 44 s after the restart, slot a, merge 40 s). There: the same loader line, the parameter reads `Y`, ordinary Wi-Fi power saving on, `notebook-check.py 192.168.1.84` clean (3,529 + 1,187 files, boot 4, no complaint of the Wi-Fi driver). The full fault took hours to appear, so the driver's complaints were watched: none in the 3 h 24 min of this boot, which ended with the restart into the build of the next row (`~/aosp/logs/wifi-lps-2026-11-18/soak-result-installed.txt`); none either in the 41 minutes of the next boot (`soak-result-wheel-build.txt` there), which ended with the restart into the build with the brightness fix; none in the 77 minutes of that boot (`soak-result-backlight-build.txt`) or in the 65 minutes of the next (`soak-result-floor-build.txt`) or in the 66 minutes of the build with the battery service (`soak-result-battery-build.txt`); none in the 15.5 minutes of the build with the power menu, which ended with the user's power off (`soak-result-power-menu-build.txt`); none in the 82 minutes of the boot of 17:13 UTC, after a restart from the power menu, which ended with the restart into the build with the Recorder (`soak-result-restart-1713.txt`); the watch goes on in that build, up to five hours of uptime (`soak-result-recorder-build.txt`). No boot with the setting has reached five hours yet |
| Build with the mouse wheel zoom (2026-11-18; `disk-vda.img` 10:20 UTC, update package 10:22 UTC, `ro.build.date` Wed Nov 18 09:47:15 UTC 2026) | **On the notebook since 12:15 UTC on 2026-11-18** (`notebook-update.py 192.168.1.84 --reboot`: package copied in 295 s, written in 203 s, Android reachable 44 s after the restart, slot b, merge 41 s). A first attempt ten minutes earlier lost its connection at the very end of the copy and wrote nothing: a watch script on the PC had reconnected adb at that moment. On the notebook: `notebook-check.py 192.168.1.84` clean (3,529 + 1,187 files, boot 5, hard disk detached, Intel graphics, the Wi-Fi setting in place, no crash, nothing not responding). Wheel notches written into the mouse's own input device each made one pinch and the map zoomed in and back; the user's own wheel made about a hundred more in the first four minutes. How much one notch zooms was measured in the VM only (the notebook showed a street map, where the measuring method does not work, and was in use). What follows is the VM. `patches/frameworks/base/0004` and the property `debug.wheel_zoom.packages=com.google.android.apps.maps` ("The mouse wheel zooms the map" under the Automotive problems below). Built in 36 minutes (a new product property repeats the analysis; the test VM was shut down for it). Tried in the VM as the notebook would get it (`notebook-update.py localhost --reboot`: written in 413 s, the new slot up 55 s after the restart, merge 60 s, Google Maps' own state kept), with a mouse made by Android's `uinput` tool, whose events take the path of a real mouse's. One notch: half a zoom level in or out about the pointer (measured +0.50 and -0.50); 3 notches 1.49; 5 in and 3 out +1.00; 6 in and 6 out back at the start. `debug.wheel_zoom.step` 100: 1.00 per notch; 25: 0.50 for two notches. With the list of apps emptied: no zoom. The pointer moved between two notches: the second zoom is about the new place. Over the app's panel the wheel scrolls the panel and the map stays; the list of Settings scrolls as before. A click 30-250 ms after a notch, in the middle of the zoom: nothing opened, nothing wrong, the next notch exact. A click on a place 0.08, 0.3 and 1.0 s after a notch: its card opens, 9 of 9, each in a freshly started Maps (in the VM a card with photos stops the app's picture afterwards: Known issues); a pin dropped after a zoom: 8 of 8. `notebook-check.py localhost` clean (3,529 + 1,187 files, no crash, nothing not responding). Tools and screenshots: `~/aosp/logs/mouse-wheel-2026-11-18/` |
| Build with the brightness fix (2026-11-18; `disk-vda.img` 12:44 UTC, update package 12:45 UTC, `ro.build.date` Wed Nov 18 12:33:39 UTC 2026) | Two files in the notebook's device directory let the graphics composer set the panel's backlight (Screen brightness row of the hardware table). Build 11.5 minutes. The built policy allows every access the composer needs (`~/aosp/logs/backlight-2026-11-18/policy-check.sh`; the notebook's policy before lacked two). As an update in a VM that ran the notebook's image: written in 432 s, slot b up 55 s after the restart, merge 70 s, markers kept, no refusal at the backlight directory any more, `notebook-check.py localhost` clean (3,530 + 1,187 files). A VM has no backlight, so the slider itself could be tried on the notebook only. **On the notebook since 13:04 UTC on 2026-11-18** (copied in 282 s, written in 186 s, reachable 48 s after the restart, slot a, merge 41 s): the backlight's files belong to `system`, the composer logs `Associated backlight intel_backlight with display 0`, Android's display service sets the brightness through it, and the panel's value was the computed one for Android's level in every pair read together (3,000, 5,085, 7,478, 7,500); it also read 2,445, the computed value of the slider's lowest position, while the user swept the slider. `notebook-check.py 192.168.1.84` clean (3,530 + 1,187 files, boot 6) |
| Build with the brightness floor and a real "never" screen timeout (2026-11-18; `disk-vda.img` 13:27 UTC, update package 13:27 UTC, `ro.build.date` Wed Nov 18 13:17:08 UTC 2026) | **On the notebook since 14:28 UTC on 2026-11-18** (copied in 216 s, written in 190 s, reachable 49 s after the restart, slot b, merge 41 s): the floor property is there from boot, Android's lowest level left the panel at 504 of 7,500 (set once on the idle notebook and put back), the timeout is still the "never" that was stored by hand, the screen held its level without input, `notebook-check.py 192.168.1.84` clean (3,530 + 1,187 files, boot 7). Not seen: the slider itself at its lowest position. What follows is the build and its VM tests. Three additions to the notebook's device directory (Screen brightness row of the hardware table): the composer's floor `vendor.hwc.drm.min_display_brightness=0.0015`, `def_screen_off_timeout` 2147483647 for a new data partition, and `config_screenBrightnessSettingMinimum` 1, so that the slider's lowest position is the floor (504 of 7,500) instead of 2,445. Build 10.5 minutes. As an update in a VM that ran the notebook's image: written in 388 s, slot b up 50 s after the restart, merge 40 s, markers kept, the floor property and a lowest setting of level 0 in place, the stored timeout still `-1` as expected, `notebook-check.py localhost` clean (3,530 + 1,187 files). From an empty disk file: first boot 35 s, timeout 2147483647 for both users, the screen not in the dimmed state half a minute after boot, no crash. A VM has no backlight: that the slider's bottom really is 504 on the panel can only be seen on the notebook |
| Build with the real battery service and a Sound screen that opens (2026-11-18; `disk-vda.img` 15:14 UTC, update package 15:16 UTC, `ro.build.date` Wed Nov 18 15:02:03 UTC 2026) | **On the notebook since 15:42 UTC on 2026-11-18** (copied in 238 s, written in 191 s, reachable 44 s after the restart, slot a, merge 41 s): the two devices carry the label, the ordinary service runs and logs `battery l=95 v=16832 ... chg=a`, `dumpsys battery` says level 95, status "not charging", AC powered (the kernel: 95, Not charging, mains online), no refusal in the kernel log, the top bar shows the icon with the bolt and "95%", Settings → Sound opens with its three sliders and three ringtone items, the brightness floor and the "never" timeout are still in place, `notebook-check.py 192.168.1.84` clean (3,537 + 1,183 files, boot 8). What follows is the build and its VM tests. What changed: `TARGET_HEALTH_HAL := default-aidl` and a label file for the battery and the mains adapter in the notebook's device directory (Battery row of the hardware table), a battery level in the top bar (`patches/packages/apps/Car/SystemUI/0002-...`, switched on by the property `debug.systembar.battery=1`, which only this device sets), and the Sound screen (`patches/packages/apps/Car/Settings/0001-...`, Known problems of the Automotive builds). Build 14.5 minutes. As an update in a VM that ran the notebook's image, where the Sound screen had just closed Settings: written in 380 s, slot b up 61 s after the restart, merge 60 s, markers kept, `notebook-check.py localhost` clean (3,537 + 1,183 files; the counts were 3,530 + 1,187: the stand-in battery service came as a system module of 4 files, the ordinary one is 7 plain files). Sound screen: opens, no crash; a tap on each slider changed the volume (media 8 → 19 → 5 of 25, alarm 6 → 4 of 7, ringer 5 → 2 of 7); the ringtone list opens. Battery: the ordinary service runs and says "no battery" (the VM has none), Android stays up, the bar shows no level; with a simulated battery the bar shows the icon and "37%", with a bolt and "95%" on mains power, and nothing again after `cmd battery reset`; at 4 % Android's low-battery notice appeared. Logs and pictures: `~/aosp/logs/battery-sound-2026-11-18/` |
| Build with the power menu (2026-11-18; `disk-vda.img` 16:30 UTC, update package 16:32 UTC, `ro.build.date` still Wed Nov 18 15:02:03 UTC 2026) | **On the notebook since 16:55 UTC on 2026-11-18** (copied in 247 s, written in 191 s, reachable 42 s after the restart, slot b, merge 40 s): short press behaviour `SHORT_PRESS_POWER_GLOBAL_ACTIONS`, the wake value true, the menu's items power and restart, both power buttons ACPI ones, the brightness floor, the "never" timeout and the battery (95 %, on mains) still in place, no crash, `notebook-check.py 192.168.1.84` clean (3,537 + 1,183 files, boot 9). The user used the button there the same evening (the boot log of boot 10, `~/aosp/logs/power-menu-2026-11-18/notebook-use/`): at 17:13:00 UTC a press opened the menu (`powerPress ... mShortPressOnPowerBehavior=10`, its window 20 ms later), a press 0.9 s later turned the screen off, the next one turned it on (`WAKE_REASON_POWER_BUTTON`) without the menu, the next opened the menu again, and Restart in it gave `reboot,userrequested` at 17:13:10. The boot before had ended with `shutdown,userrequested` after 15.5 minutes, what Power off gives; its log had stopped by then, so the way it was asked for is not recorded. The button itself was never pressed from the PC. What follows is the build and its VM tests. What changed: a press of the power button opens a menu with Power off and Restart, and turns a dark screen on (Power button row of the hardware table); `patches/frameworks/base/0005-...` and three values in the notebook's overlay. Two builds: the first one (16:08 UTC, 13 minutes) had the menu but its power button still did not turn a dark screen on, which no image of this tree does (behaviour of the 15:14 build, checked in the same VM); the second added the overlay value (6 minutes). Tried in a VM made from the notebook's image of 15:14 UTC: the first build installed as an update (written in 356 s, slot b up 55 s after the restart, merge 70 s), then the second over it (written in 329 s, slot a up 55 s after the restart, merge 59 s, markers kept, `notebook-check.py localhost` clean with 3,537 + 1,183 files). With QEMU's ACPI power button: the menu 20 ms after the press, a second press turned the screen off and closed the menu, the next one turned it on without the menu, a tap beside the menu and Back closed it, and the next press opened it again; Restart (`reboot,userrequested`) and Power off (`shutdown,userrequested`, `reboot: Power down`) did what they say. The VM went from the notebook's build (15:14 UTC) to this one in two steps, through the build of 16:08 UTC; the notebook went in one. Logs and pictures: `~/aosp/logs/power-menu-2026-11-18/` |
| Build with the Recorder (2026-11-18; `disk-vda.img` 18:13 UTC, update package 18:14 UTC, `ro.build.date` Wed Nov 18 17:46:40 UTC 2026) | **On the notebook since 18:43 UTC on 2026-11-18** (the app itself was there from 17:44 UTC, installed over adb with its three permissions granted by hand; then the user's "install and restart": copied in 251 s, written in 195 s, reachable 48 s after the restart, slot a, merge 40 s): Android's cache of parsed apps rebuilt at that boot, the app built in with the adb copy as its update and the three permissions granted, a recording opens in the music player at once (both stubs at -2), the built-in microphone listed, the brightness floor, the "never" timeout, the Wi-Fi setting and the power menu still in place, no crash, `notebook-check.py 192.168.1.84` clean (3,541 + 1,183 files, boot 12). Not done there: a recording (it would record the room). What follows is the build and its VM tests. What changed: LineageOS's Recorder app (`packages/apps/Recorder`, already in the source tree) in the notebook's device makefile, with its three permissions from the first start (`device/xiaomi/tm1709/configs/recorder/`), and `patches/packages/services/Car/0002-...`: the car's stub app answered an audio file at the same priority as the music player, so the Recorder's Play button opened an "Open with" chooser (Android Open Source Music Player, Activity Stub, Activity Stub). Builds: 4.9 minutes for the app alone, 10.5 for the image after each change. In a VM that ran the notebook's build of 16:30 UTC: the app installed over adb as on the notebook asked, at the first press of its record button, for the microphone, notifications and "make and manage phone calls" (all three are required); then 12.8 s recorded (WAV, 2.2 MB; silence, the headless VM's sound card has no input), listed, and played by the music player's preview after the chooser. Then two updates: the build of 17:56 UTC with the app and permissions built in (written in 272 s, slot b up 66 s after the restart, merge 50 s), and this one (written in 367 s, slot a up 55 s, merge 80 s): the app became a system app with the adb copy kept as its update, permissions and the recording kept, and after the second update Play still showed the chooser until Android's cache of parsed apps was cleared (CLAUDE.md, item on the Recorder; the notebook's update rebuilds that cache by itself, as the first of the two did); then Play opened the preview at once and it played. `notebook-check.py localhost` clean (3,541 + 1,183 files). From an empty disk file: first boot 35 s, the three permissions granted for users 0 and 10, location not, the first press recorded at once. The VM went from the notebook's build to this one in two steps; the notebook would go in one. Logs and pictures: `~/aosp/logs/recorder-2026-11-18/` |

What an update does not protect against:

- **The old slot is a way back only until the new one has started once.** After that start Android merges the new slot into place (a minute in the VM) and the old build is gone. A build that boots but is broken can be replaced by another update, or by writing the disk from the PC.
- **An update needs adb, so it needs a build whose network works.** If a new build boots and has no Wi-Fi, the way back is to write the disk again with `card-write.sh` (which erases the user data): take the SSD out, or start the notebook from a Linux live USB stick and use `--internal`.
- **GRUB and its menu exist once, not per slot** (the EFI partition), and an update overwrites them while the old slot still runs. A build with a broken boot menu breaks both slots.
- `getprop ro.build.date` does not tell builds apart (it often stays the same from one build to the next). `notebook-check.py ADDRESS` after the update does: it compares every file with the build output.
- `card-check.py` compares a disk with the image it was written from. After the first update the system partitions differ from every image, by design, and the script says so.

#### The SD card period (2026-11-14 to 2026-11-17)

The notebook first ran from a 32 GB microSD card in a USB reader (`14cd:1212`, USB 2.0, about 8 MB/s). On 2026-11-17, with the notebook running from the SSD, the user dropped that way of booting and every workaround for it was taken out of the image. **An image built since then must not be run from that reader.** Another reader, or an SSD in a USB adapter, has never been tried.

What the reader did: **it returned wrong data, without any error, for a read that was in progress when a USB control request reached it**, and Android sends such a request at every boot (its USB service asks every USB device for its name once the system server is ready, at the moment a boot reads the most files). Android does not notice a wrong read: the system partitions are not verified, the damaged copy of a file stays in memory until the next boot, and whatever executes it crashes. That was the one cause of every bad boot of 2026-11-15: restart loops, a boot without Wi-Fi, crash loops behind the boot animation. Measured on the notebook with one process reading 37 files (472 MB) fresh from the card: all right when nothing else talked to the reader, 5 files wrong with that request sent once every 5 seconds, 29 wrong with four a second. The card itself was good (full write and read-back test on the PC).

| Removed on 2026-11-17 | What it was for |
|---|---|
| `tm1709-readerguard` (start-up step) | Closed the reader's USB device node before Android's USB service could open it, so the request was never sent. The actual fix: six boots in a row were clean with it on 2026-11-16 |
| `usb-storage.quirks=14cd:1212:m` on the kernel command line | At most 32 KiB per transfer; the reader also failed, more rarely, when several files were read at once with larger transfers |
| `ro.hw_timeout_multiplier=6` and a patch to `packages/services/Car` | Six-fold time limits, so that apps read from the slow card were not closed while starting. Back to the car product's factor 2 (30 s to start) |
| A patch to `frameworks/base` (wait for the storage service) | Let that wait follow the same factor; it is a fixed 20 s again |
| The reader checks of `notebook-check.py` | Reported the reader's setting and whether its device node was closed |

**Kept although it was made for the card: uncompressed system modules** (`PRODUCT_COMPRESSED_APEX := false`). It was set so that a wrong read crashed one process and left a log instead of restarting the machine without a word. It cannot go: once a build without compressed modules has completed a boot, Android 17 mounts every module before `/data` from then on (it leaves a marker in `/metadata`), and a build with compressed modules installed on top of that does not start. Tried in the VM on 2026-11-17 with the first build of the clean-up: the new slot restarted 12 s into each of its three attempts (`netbpfload-missing`: the network loader sits in a module that was not mounted), GRUB went back to the old slot, and the data was untouched. The notebook's SSD has that marker too.

Also kept, because they are not about the card: the boot log service (kernel log and logcat of the last three boots on the `bootlog` partition), `tm1709-diskguard`, the boot-disk parameter, the launcher's restart of the map, `card-write.sh` and `card-check.py` (they work on any disk), and `vm-run.sh --card FILE` without `--sata`, which puts a disk file into an emulated USB reader.

The last commit with the workarounds is `40d2b66`; its `README.md` and `CLAUDE.md` have the full account, with every measurement. Logs and test tools: `~/aosp/logs/tm1709-car-restart-2026-11-15-2332/`, `~/aosp/logs/tm1709-car-first-boot-2026-11-15/`, `~/aosp/logs/notebook-check-20261116-083840` (the six clean boots).

### Android Automotive, for the VM and for the notebook

The same two targets with AOSP's car product in place of the PC one: CarService and the `android.car` APIs, the car launcher, system UI, Settings and apps, and a simulated vehicle (AOSP's reference Vehicle HAL: speed, gear, fuel level and so on are made-up values, nothing is connected to a real car). Android starts as the user "Driver" (user 10); user 0 is a system user without a screen, as on every Android Automotive device.

Each is a device of its own, so its build output and VM disks sit next to the PC build's and nothing is overwritten:

| Target | `AOSP_DEVICE` | Product | Image | VM disks |
|---|---|---|---|---|
| VM | `virtio_x86_64_car` | `aosp_virtio_x86_64_car` | `~/aosp/out/target/product/virtio_x86_64_car/disk-vda.img` (13 GiB) | `~/aosp/vm-car` |
| Notebook | `tm1709_car` | `aosp_tm1709_car` | `~/aosp/out/target/product/tm1709_car/disk-vda.img` (13 GiB, two slots, since 18:05 UTC on 2026-11-16) and the update package `aosp_tm1709_car-ota.zip` next to it | on the SSD |

| Piece | State (2026-11-15) |
|---|---|
| VM image | Built: 47 minutes after the PC builds (29,165 steps), later rebuilds 10 minutes |
| VM boot | Done: the car launcher shows at 1280x800, drawn by the host GPU. Checked over adb: the feature `android.hardware.type.automotive`, `car_service`, `android.car` on the boot classpath, the Vehicle, audio control and radio HALs, and vehicle properties read through CarService (speed 0, gear "park"). The first boot took 7 to 11 minutes while a build was running at the same time |
| Notebook image | Built: 12 minutes after the VM image (the compiled code is shared). Rebuilt on 2026-11-15 with the boot log service and the card reader setting (5 minutes), that evening with the map card fix and the launcher setting for the map (8 minutes), and at 22:45 with uncompressed system modules and the crash record of the boot log (7 minutes; the system partition grew from 1,393 to 1,594 MiB), and on 2026-11-16 at 00:08 with the step that keeps Android's USB service away from the card reader (7 minutes; on the notebook's card since the morning of 2026-11-16). On 2026-11-17 rebuilt without the SD card workarounds (11 minutes; "The SD card period" above). The PC image `tm1709/disk-vda.img` has not been rebuilt and has none of these yet |
| Notebook image in the VM (`--card`) | Done: boots in 2-3.5 minutes from an emulated card reader with the same checks passing; `/data` is the card's own partition (23 GB). A restart works (41 s), and the boot logs of both boots can be read back with `card-check.py`, also after a power cut. The image of 22:45 on 2026-11-15: first boot in 41 s (nothing to unpack), no module behind verity (`dmctl list devices`), `notebook-check.py localhost` clean on the first and the third boot (3,516 + 1,183 files), and after a kernel panic made on purpose (`echo c > /proc/sysrq-trigger`) the VM restarted and the next boot had the panic's trace in `/cache/bootlog/boot-2/pstore`. The image of 00:08 on 2026-11-16: first boot in 30 s and a restart, the emulated reader's device node closed in both and skipped by Android's USB service, `notebook-check.py localhost` clean in both (3,518 + 1,183 files) |
| Notebook image on the notebook | First boot done on 2026-11-15 (6 minutes): the car launcher is on screen for the user "Driver", drawn by the Intel GPU, with `android.hardware.type.automotive`, `car_service` and the vehicle properties present. Three later boots completed, one of them without Wi-Fi because of a damaged read from the card; see the notebook's hardware table above |
| Google Maps and microG in the image; shared storage fix | Built for both on 2026-11-16 (VM: 8.5 minutes for the apps and 4 more for the fix; notebook: 9 minutes; the product partition grew from 517 to 988 MiB, the disk images keep their sizes). Checked in the VM with empty user data, the VM image and the notebook image from a card file: Google Maps is in the map card at the first boot and after a restart, and `notebook-check.py localhost` is clean. On the notebook's card since that afternoon (the image built at 12:15 UTC): `notebook-check.py` is clean and the apps are there, but Android closed Google Maps at start-up in both boots and the map card stayed red until `scripts/car-map.sh` was run (next row). See "Google Maps, with microG" below |
| Map card starts its app again; longer time limits on the notebook | Built for both car images on 2026-11-16 (notebook image 15:18 UTC, VM image 15:24 UTC; 3 to 9 minutes each). Three changes: the launcher starts the map again when its app has died, Android's time limits are six times the default on the notebook (twice on any car build), and Android's wait for its storage service follows that factor. Checked in the VM with the notebook image booted from a card file limited to the card reader's speed (8 MB/s): in two restarts the map was in the card after one start, nothing was closed, shared storage was mounted at the first attempt, and `notebook-check.py localhost` is clean. The VM image: map in the card at first boot, back 2 s after `kill -9`. The SD card never got it (it had the image of 12:15 UTC); the notebook has it since 2026-11-17, with the images on its SSD. The notebook image of 15:18 UTC (single slot, 5 GiB) is kept as `~/aosp/images/tm1709_car-single-slot-20261116-1518utc.img`; the image in the build output is now the two-slot one, with the same three changes. See the first of the known problems under "Android Automotive" |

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

#### A map on the home screen

AOSP has no maps app, so the map card of the car launcher shows a placeholder. `scripts/car-map.sh` installs [Organic Maps](https://organicmaps.app) (offline maps from OpenStreetMap, free software) on a running build and makes the card show it. Nothing is rebuilt and nothing on the card or the VM disk is erased.

An image built with Google Maps (next section) has its map in the card already. On such an image, or where Google Maps was installed by hand, the script installs nothing: it only looks after the card (it restarts Google Maps and the launcher when the card is red or the app's window has left the card, and moves the window to the front when it is hidden behind the home screen) and names the command that hands the card to Organic Maps instead.

```bash
# Once: put OrganicMaps-<version>-web-release.apk from
# https://github.com/organicmaps/organicmaps/releases into ~/aosp/apps/organicmaps/
scripts/car-map.sh localhost      # the VM
scripts/car-map.sh ADDRESS        # the notebook (ADDRESS from Settings -> About)
```

Then, on the screen, in the map card:

1. Allow the location permission and tap DOWNLOAD (the world overview map, 70 MB).
2. Menu (three lines) → Settings → Save maps to → **Internal private storage** → OK. Needed only on an image built before the afternoon of 2026-11-16: there the app is killed ten seconds after every start-up while its maps are on shared storage (see the known problems below). Running the script again says whether this step is still open.
3. Menu → Download Maps for the countries you need; the world map alone shows only main roads and towns.

What the script does: it installs the app, switches on the launcher setting that names it (`CarLauncherMapOverlayLocal`, part of images built since 2026-11-15, otherwise installed from the build output), and disables AOSP's placeholder for the Driver, because the launcher uses that setting only while Android knows no maps app. On an image built before the multi-window fix it also sets `enable_freeform_support` and asks for one restart. All of this is kept in Android's data: run the script again after the disk was rewritten or the VM recreated. Run with everything already in place, it installs and restarts nothing and only reports the state, with one exception: when it finds the app's window outside the card (see below), it restarts the app and the launcher, which puts the map back.

The map lives in the card only; there is no full-screen map. Its icon, in the bar at the bottom or in the list of all apps, shows the home screen. **On an image built before 20:42 UTC on 2026-11-16, do not tap its icon in the list of all apps, and do not press Home while the home screen shows**: either leaves the card white (see the known problems below). `scripts/car-map.sh ADDRESS` puts the map back.

| Checked on 2026-11-15 | Result |
|---|---|
| VM, image built that day (`vm-create.sh` into a new directory) | Placeholder before the script; after it the first-start screens and then the map in the card. Map still there after a restart, and tapping the icon from Settings shows the home screen |
| VM in `~/aosp/vm-car`, older image | The same, after the one restart the script asks for |
| Notebook image rebuilt that evening, booted in the VM from an emulated card | Placeholder in the card before the script (so the multi-window fix is in), the app's first-start screens in the card after it |
| Notebook, card rewritten with that image | The script ran without a restart and the card shows the app's first-start screen, drawn by the Intel GPU; `notebook-check.py` found the boot clean (4,699 files, none wrong). The steps inside the app (world map, storage setting) and a restart with the map in place were not checked there |

#### Google Maps, with microG

Google Maps needs Google Play services, which AOSP does not have. [microG](https://microg.org) is a free replacement for them; the LineageOS framework in this tree lets microG's official builds present Google's signature on debuggable builds (`MicrogUtils`), which is all the system has to provide.

**Since 2026-11-16 the Automotive builds put both into the image**, when they find the files. The files are neither in this repository nor in the source tree; download them once:

| File in `~/aosp/apps/` | From |
|---|---|
| `microg/com.google.android.gms-<number>.apk` (microG Services) | https://github.com/microg/GmsCore/releases; not the `-hw` files, which are for Huawei devices |
| `microg/com.android.vending-<number>.apk` (microG Companion) | the same release |
| `googlemaps/com.google.android.apps.maps_*.apk` (Google Maps) | apkmirror.com, a build that contains x86_64 (the "universal" one): these images run nothing else |

Used here: microG v0.3.18.252432 and Google Maps 26.45.01. `SHA256SUMS` is next to the files; the Maps file has the checksum that the mirror's page shows and Google's signature.

The next Automotive build (`AOSP_DEVICE=virtio_x86_64_car` or `tm1709_car`, commands above) prints `installing microG and Google Maps into the source tree` with the three file names. The image then has, from its first start:

- microG Services, microG Companion and Google Maps as preinstalled apps in `/product/app`, the files unchanged and with their own signatures;
- their permissions granted for every user (`/product/etc/default-permissions/local-google-apps.xml`): location and notifications for both, and for microG also background location, phone state, accounts, Bluetooth and storage. Contacts and SMS are left out; microG asks for them when a Google account is set up;
- microG exempt from battery saving;
- no maps placeholder: Google Maps answers the launcher's question for a maps app, so it is the app in the map card of the home screen.

With one of the three files missing the build says so and makes the image as before (placeholder; Organic Maps through `car-map.sh`), which is also the way back: move the files out of `~/aosp/apps/` and build. For a new version replace the file (the newest of each is used) and build. The module definitions are in `device/local/apps/google/`.

Writing an image to the card erases user data. Maps then starts with its "Sign in / Skip" screen again, and offline maps, the Google account and microG's settings have to be set up again.

| Checked on 2026-11-16 in the VM, each time with empty user data | Result |
|---|---|
| VM image, first boot (3.5-4 minutes) | Google Maps is in the map card with its "Sign in / Skip" screen, and after Skip with the map. All the listed permissions are granted for users 0 and 10 (`dumpsys package`), microG is on the battery-saving exemption list, and Maps has loaded microG's libraries from the image (`/product/app/MicrogServicesPrebuilt/lib/x86_64`). microG Settings → Self-Check: "System spoofs signature", the four checks of the two packages and the location permissions are ticked; "microG Services Framework installed" is not, as before |
| VM image, restart (40 s) | Maps is in the card with the map, without the sign-in screen; no storage reset in the log |
| Notebook image in the VM from a card file, first boot (45 s) and restart (39 s) | The same. `scripts/notebook-check.py localhost`: 3,528 + 1,183 files, none wrong |
| `scripts/car-map.sh localhost` on such an image | Says "map card: belongs to com.google.android.apps.maps", installs nothing, and prints the command that gives the card to Organic Maps. After that command (`adb shell pm disable-user --user 10 com.google.android.apps.maps`) the script puts Organic Maps into the card; `pm enable --user 10 com.google.android.apps.maps` and `am force-stop --user 10 com.android.car.carlauncher` bring Google Maps back |
| `scripts/car-map.sh localhost` with Google Maps in a white or red card (`~/aosp/vm-car`: older image, Maps installed by hand) | Red card after start-up (that image has the storage reset): the script restarts the launcher and the map is back. White card after a full-screen start of Maps, as the icon in the list of all apps does it: the script restarts Maps and the launcher and the map is back. With the map in the card it changes nothing. The white card was also made and repaired on a fresh VM from the image with Google Maps built in |
| Notebook, the image built at 12:15 UTC, written to the card by the user that afternoon; boots 1 and 2 | `scripts/notebook-check.py 192.168.1.84` after boot 2: clean (3,528 + 1,183 files). microG, its companion and Maps are in `/product/app`, shared storage is mounted without a reset (after 3 and 7 s), the Intel GPU draws. **The map card was red after both boots**: Android closed Maps for not finishing its start within 30 s (known problems below). `scripts/car-map.sh 192.168.1.84` 13 minutes after boot 2: "the app was not running", launcher restarted, the map is in the card |
| Notebook image built at 15:18 UTC (launcher, time limits, storage wait), in the VM from a card file limited to 8 MB/s | Two restarts at that limit, about 3 minutes each (the first boot, without the limit, took 53 s): Maps started once, first screen 30 s after its process start, nothing closed, shared storage mounted at the first attempt (33 s and 14 s after the service was bound; the limit used to be 20 s). `scripts/notebook-check.py localhost`: 3,528 + 1,183 files, none wrong, "not responding since boot: none". A first boot at that limit was done with the build before this one (14:51 UTC, without the storage change): 7.5 minutes, Maps in the card after one start, nothing closed. The time limits and the storage wait were for the card's speed and were removed on 2026-11-17 ("The SD card period") |

The apps are not compiled during the build; Android verifies them at the first boot (`pm art dump`: `status=verify`, `reason=first-boot`). In the VM Maps was on screen 0.7 s after its start at the second boot; from the SD card its first start took 49 s when it was installed by hand; on the SSD it has not been timed.

What Google Maps can do here was looked at earlier the same day, with the same three files installed by hand on images without them (`adb install` for the two microG files, `pm grant` of microG's permissions for users 0 and 10, `adb install -g` for Maps). That is still the way for an image built without the files:

| Checked on 2026-11-16, apps installed by hand | Result |
|---|---|
| VM: microG Settings → Self-Check | "System spoofs signature" is ticked, and so are the four checks of the two installed packages. "microG Services Framework installed" is not: that third package is not in the release and Maps did not need it |
| VM: Google Maps full-screen, no Google account (Skip) | Map, search with place details and photos, a route with live traffic |
| VM: position | With a test GPS position (`su 0 cmd location providers add-test-provider gps`, then `set-test-provider-enabled gps true` and `set-test-provider-location gps --location LAT,LON`) the blue dot is there and turn-by-turn navigation starts |
| VM: restart, image without the storage fix | microG and Maps are still there, and **the card is red**: Maps keeps its map cache on shared storage (`/storage/emulated/10/Android/data/com.google.android.apps.maps/cache/`), has no setting for it, and was killed by the storage reset ten seconds after start-up. Opening any app and returning brings the map back. Images built since that afternoon have no such reset (known problems below) |
| VM: Maps icon in the list of all apps | Blanks the card (white) and shows no full-screen map, as with Organic Maps. `am force-stop --user 10` of `com.google.android.apps.maps` and of `com.android.car.carlauncher` repairs it, and since that afternoon `scripts/car-map.sh ADDRESS` does that. Fixed in the image of the next row |
| VM, notebook image built 20:42 UTC on 2026-11-16 (two patches: the window manager and the car SystemUI), installed over adb into the running VM (`notebook-update.py localhost --reboot`: written in 266 s, restart 55 s, merge 60 s) | The map stays in the card after: Home pressed on the home screen (key, and the button in the bar; four times in a row), Home from Settings and Home again, Maps tapped in the list of all apps (three times; the home screen comes forward with the map), `kill -9` of Maps (back within 12 s). Before the update the same scripted steps left the card white (100% of its area) each time. `notebook-check.py localhost` clean (3,531 + 1,187 files). Logs and screenshots: `~/aosp/logs/car-map-white-2026-11-16/` |
| Notebook: the same three installs over Wi-Fi (the 292 MB Maps file took 91 s), then `am force-stop --user 10` of both map apps and of the launcher | Google Maps is in the map card, drawn by the Intel GPU. Its first start took 49 s, and it was killed once right after its first screen: "not responding" to a tap for 10 s, its main thread waiting in `fsync` while the card was still busy with the install (the card turned red). Started again it came up at once and stayed. A restart of the notebook with Google Maps in the card was not checked |

Not tried: signing in to a Google account, and a position without GPS. The notebook has no GPS, so Maps shows no blue dot there; microG can find a position from the Wi-Fi networks around through an online service, which is off until switched on (microG Settings → Location → Wi-Fi location → Request from online service; it sends the list of nearby networks to that service). Screenshots and logs: `~/aosp/logs/car-googlemaps-2026-11-16/`.

Known problems of the Automotive builds:

- **Settings → Sound opens in images built since 15:14 UTC on 2026-11-18** (`patches/packages/apps/Car/Settings/0001-sound-screen-opens-without-dynamic-audio-routing.patch`; only the notebook's car image has been rebuilt; on the notebook since 15:42 UTC that day, where the screen opens); **in older images it closes Settings**, and so does the "Sound settings" button behind the speaker icon of the top bar. The screen's first item, "audio output", asks CarService for the device that media plays on, which CarService answers only with car-style audio routing switched on. These builds use Android's ordinary routing to the sound card, the answer is an exception, and the item had no check for that. The patched item leaves itself out; the rest of the screen works with ordinary routing. Tried in the VM: three sliders (media, alarm, ringer), each of which changed Android's volume, and the three ringtone choices, whose list opens. Car-style routing itself is not switched on (CarService does accept a car audio configuration that routes to a built-in speaker; not tried), so there is no choice of output device.
- **The notebook's hardware state is the same as in the PC build** (table above): the webcam does not work yet. Screen brightness works since the build of 12:44 UTC on 2026-11-18; the battery level is real in the build of 15:14 UTC that day, which also shows it in the top bar.
- **Radio shows made-up stations** (AOSP's reference radio HAL).
- **The mouse wheel zooms the map in images built since 10:20 UTC on 2026-11-18** (`patches/frameworks/base/0004-mouse-wheel-zooms-the-named-apps.patch`; on the notebook since 12:15 UTC that day). Google Maps itself does nothing with a mouse wheel: the events reach the app and come back unused, with Ctrl held too (measured on the notebook that day). So for the apps named in the property `debug.wheel_zoom.packages` (Google Maps; set in `device/local/products/aosp_car.mk`) Android's view layer turns every wheel step that the app neither handled nor scrolled on into a two-finger pinch at the pointer: one notch is half a zoom level, and the place under the pointer stays where it is. The app's lists still scroll (the panel of Google Maps). On a running system, until the next restart: `adb shell su 0 setprop debug.wheel_zoom.step 100` makes a notch a whole zoom level (hundredths of a level, 5 to 200; 50 without it), `adb shell su 0 setprop debug.wheel_zoom.packages ''` switches the zoom off, and more apps are package names with commas between them. Known limits: a fast flick of the wheel zooms more than its notches say (Android multiplies wheel steps that come faster than 15 a second, by up to four); over a part of the app that is neither the map nor a list the wheel does nothing visible; at the end of the panel's list, with the pointer newly placed on a row that scrolls sideways, a step moves that row. In an image without it: a double click zooms in, and a click followed at once by a second press and a drag zooms smoothly (down = in, up = out). The touchpad's two-finger pinch was not tried.
- **AOSP has no maps app**, only a placeholder that says "No maps application installed". An image built with the Google Maps files has Google Maps in the map card of the home screen; for any other image `scripts/car-map.sh` installs Organic Maps and puts it there. Both are described above.
- **A red map card means that the app in it died; the launcher of these builds starts it again by itself** (`patches/packages/apps/Car/Launcher/`). AOSP's launcher does that only on a "user" build; on this project's "userdebug" builds it painted the card red and left it. The patched one starts the map 2 s after the app died, with a growing pause (4, 8, ... 30 s) if it keeps dying. After a kill at start-up Android removes the first new start at once and the second one stays, which costs 6 s. `adb shell setprop debug.carlauncher.map_stays_dead 1` and `adb shell am force-stop --user 10 com.android.car.carlauncher` give the red card back, for looking into an app that keeps dying. On an image built before 15:18 UTC on 2026-11-16, `scripts/car-map.sh ADDRESS` brings the map back (it restarts the launcher), and so does opening any app and returning.

  This came from the SD card: Android gives an app a fixed time to start, 30 s on a car build, and a car build closes an app that misses it without asking. Read from the card at about 8 MB/s, Google Maps missed it in both boots of the first image that had it built in. Two more changes made then were only for that speed and were removed on 2026-11-17 ("The SD card period"): six-fold time limits on the notebook, and a longer wait for Android's storage service. `scripts/notebook-check.py ADDRESS` lists every process that Android declared "not responding" since the boot.
- **The map card of the home screen is blank (white) with an image built before the evening of 2026-11-15**, which is what the notebook's card held until it was rewritten that evening with the rebuilt `tm1709_car/disk-vda.img` (20:46). The launcher shows the maps app in a window embedded in the home screen, and Android had multi-window switched off, because the car products declared none of the features that enable it. `aosp_car.mk` now declares one, as AOSP's car emulator does. For an older image, `adb shell settings put global enable_freeform_support 1` and a restart have the same effect (`car-map.sh` does this by itself; checked in the VM only).
- **Fixed in images built since 20:42 UTC on 2026-11-16; in older images tapping Home while the home screen is already showing blanks the map card** (white), with the placeholder as well as with a map. Opening any app and returning brings it back; tapping Home again does not, and `scripts/car-map.sh ADDRESS` does (it starts the map app the way its icon does, which moves its window to the front). Seen in the VM with both images on 2026-11-15 and measured there on 2026-11-16: the window manager moves the home screen's task above the map's task (`wm_task_to_front` for the launcher, the map's task below it in `dumpsys activity containers`), the launcher asks for the map to be shown again, and the car SystemUI passes that to a call of the window manager's shell that returns at once because the shell's own record still says "visible" (`TaskViewTransitions.setTaskViewVisible`). The fix is `patches/packages/apps/Car/SystemUI/0001-...`: in that case the car SystemUI now asks the shell to move the task to the top (`reorderTaskViewTask`). Only the notebook's car image has been rebuilt with this fix and the next one; the VM's car image (`virtio_x86_64_car`, built 15:24 UTC) gets them at its next build, which needs about 46 GB of free memory (its Soong analysis was stopped by the kernel for lack of memory that evening, with a VM running next to it).
- **Fixed in images built since 20:42 UTC on 2026-11-16 (`patches/frameworks/base/0003-...`: a task that lives in a task view keeps its window mode when it is started from a full-screen activity; the tap then shows the home screen with the map); in older images tapping the map app's icon in the list of all apps blanks the map card** (white), and it stays white. The launcher keeps the app in a window embedded in the home screen. A start from the list of all apps takes over the full-screen mode of that list (`TaskLaunchParamsModifier: inherit-from-source=fullscreen` in the log), so the app's window becomes a full-screen one; the launcher at once comes in front of it, as it does whenever the map app is started, and its card no longer has a window to show. Opening another app and returning does not bring it back, nor does the app's icon in the bar. Restarting the app and the launcher does, and `scripts/car-map.sh ADDRESS` does that when it finds the window outside the card (or restart Android). The icon in the bar at the bottom is harmless: a start from there keeps the window's mode. This is what blanked the card on the notebook on the evening of 2026-11-15; reproduced and repaired in the VM the same evening (`~/aosp/logs/car-map-card-2026-11-15/vm-card-white-after-app-list-tap.png`, `vm-card-repaired-by-script.png`).
- **Fixed in images built since the afternoon of 2026-11-16 (the notebook's SSD has such an image); in older images Android unmounts shared storage once, about ten seconds after every start-up, and kills every app that has files open there.** On a car build the system user (user 0) has no screen. LineageOS changed the moment at which Android looks up its storage service from "user 0 is unlocked" (AOSP) to "the first full user is unlocked" (commit `3b74ebcb4ed0` in its `frameworks/base`, so that another user can be unlocked before the system user), and a system user without a screen is not a full user. Its shared storage is still mounted right after it is unlocked; that mount found no service and failed at every boot ("Failed to mount volume VolumeInfo{emulated;0}", "Scheduling reset in 10s" in logcat), and the reset that follows takes the Driver's shared storage (`/storage/emulated/10`) away for a moment. An app started by hand later is not affected. An app in the map card is started at boot: Organic Maps with its maps on shared storage (the app's default) and Google Maps (always) were killed at every boot and the card turned red, the launcher's sign for "the map crashed"; it comes back after opening any app and returning. The fix is this project's first change to the source tree itself, `patches/frameworks/base/0001-storage-ready-for-headless-system-user.patch`: the lookup also happens for the system user when it has the storage service. `build-aosp.sh` applies it and `sync.sh` takes it out again. With it the log has "Mounted volume VolumeInfo{emulated;0}" at the first attempt and no reset (VM image and notebook image in the VM, first boot and restart).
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
| Apps that are downloaded, not built | `~/aosp/apps` (`organicmaps/`, `microg/`, `googlemaps/`) |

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
| `scripts/env.sh` | Paths and settings shared by all scripts |
| `scripts/image-build.sh` | Builds the Docker image |
| `scripts/container.sh` | Runs a command or shell in the build container |
| `scripts/sync.sh` | `repo init` and `repo sync` |
| `scripts/reset-unfetched.py` | Called by `sync.sh`: makes never-finished repositories new again so they are fetched without history; a dry run reports sync progress |
| `scripts/build-kernel.sh` | Stage 1: prebuilt kernel |
| `scripts/build-aosp.sh` | Stage 2: Android disk image |
| `scripts/vm-create.sh` | Creates the VM disks |
| `scripts/vm-run.sh` | Starts QEMU. `--card FILE` boots a notebook disk file from an emulated USB reader, with `--sata` from an internal SATA disk |
| `scripts/qmp.py` | Screenshots, key presses, power control |
| `device/local/products/` | This project's AOSP product for the VM and the settings shared by its AOSP products; copied into the source tree by the build scripts |
| `scripts/card-write.sh` | Notebook: writes the disk image to an SD card or an SSD (on USB, or with `--internal` a SATA disk inside the computer; or a test file) and adds the `bootlog` and `userdata` partitions |
| `scripts/notebook-update.py` | Notebook (two-slot image): installs a new build over adb into the unused slot, while Android runs; user data stays. `--reboot` restarts into it and waits for the result |
| `scripts/card-check.py` | Notebook: compares a card (or a test file) with the image it was written from, partition by partition, copies the small partitions Android writes to, and extracts the boot logs. Reads only |
| `scripts/notebook-check.py` | Notebook: checks the running Android over adb: where the system disk is (USB or internal SATA), on USB the card reader setting and whether the reader is closed to Android's USB service, whether another internal disk is visible, kernel log (a USB device that was reset or unplugged counts as an error only while the system disk is on USB), processes that crashed or were declared "not responding" since the boot, crashes, and every system file and every file inside the mounted modules against the build output. Can restart the notebook N times and check each boot |
| `device/xiaomi/tm1709/configs/bootlog/` | Notebook: service that keeps the kernel log and logcat of the last three boots on the `bootlog` partition (`/mnt/vendor/bootlog`; `/cache/bootlog` in single-slot images), and the kernel's last messages of a boot that ended in a kernel crash |
| `scripts/notebook-firmware.sh` | Notebook: copies the Bluetooth and graphics firmware from this PC into the device configuration |
| `scripts/car-map.sh` | Android Automotive: installs Organic Maps on a running build (VM or notebook) and puts it into the map card of the home screen. Where Google Maps has the card, it only repairs a white or red card (app not running, its window outside the card, or hidden behind the home screen) |
| `device/xiaomi/tm1709/` | Notebook: device configuration, layered on LineageOS's `virtio_x86_64` device; copied into the source tree by the build scripts |
| `device/local/products/aosp_car.mk` | Android Automotive: what both car products inherit in place of AOSP's PC/tablet base, with the reasons for each setting |
| `device/local/products/rro/` | Android Automotive: this project's CarService settings (no demo "user notice" at first start), and the launcher setting that puts Organic Maps into the map card |
| `device/local/virtio_x86_64_car/`, `device/xiaomi/tm1709_car/` | Android Automotive: the two car devices, each a thin layer over the PC device |
| `device/local/apps/google/` | Android Automotive: the definitions that make microG and Google Maps preinstalled apps, with their permissions. The APK files stay in `~/aosp/apps/`; the build copies both into the source tree when the files are there |
| `device/local/products/BoardConfigLocalApps.mk` | Android Automotive: the one board setting those apps need (microG's native libraries are installed next to its APK as plain files) |
| `patches/` | Changes to the source tree itself (nine; two more, for the SD card's speed, were removed on 2026-11-17), one file per change with its reason at the top, under the path of the repository it applies to. Applied by `build-aosp.sh`, taken out by `sync.sh` before it runs `repo sync`. A patch can be edited or removed here: the build keeps a copy of what it applied in the source tree (`.project-patches`) and takes the old version out first |
| `docs/hardware/tm1709/` | Notebook: hardware inventory and the script that collected it |
| `docs/lineageos-x86_64-qemu.md` | The procedure that worked, in detail: commands under each script, problems and their causes, measured times and sizes |

## Sources

- LineageOS wiki, "Building and installing for libvirt QEMU virtual machine": https://wiki.lineageos.org/libvirt-qemu
- Device trees (branch `lineage-24.0`): https://github.com/LineageOS/android_device_virt_virtio_x86_64, https://github.com/LineageOS/android_device_virt_virtio-common, https://github.com/LineageOS/android_device_virt_virt-common, https://github.com/LineageOS/android_device_mainline_common
- Community QEMU launcher for the same disk images: https://github.com/jqssun/android-lineage-qemu
