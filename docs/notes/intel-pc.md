# One image for the notebook and for Intel PCs (Intel NUC), since 2026-12-17

The user, after a tester was found for a NUC: "Can we have universal image for intel nuc and for the Xiaomi Laptop?" The notebook's image (`aosp_tm1709_car`) now is that image. The additions are in `device/x86_64_pc/intel_pc/`, which is not a device of its own: `device/x86_64_pc/tm1709` includes it. **On the notebook since the evening of 2026-12-17; no NUC has run it yet.**

## What was added

| Part | How |
|---|---|
| NVMe disks, also behind Intel's VMD controller | Built into the kernel |
| Wired network: I217-I219 (`e1000e`), I210/I211 (`igb`), I225/I226 (`igc`) | Modules |
| Wi-Fi from the 7265 to the BE200 (`iwlwifi` with `iwlmvm` or `iwlmld`) | Modules, 20 firmware files here and the rest from `external/linux-firmware` |
| Bluetooth of the same chips (`btusb`, `btintel`: were there) | Firmware |
| Graphics of the 6th to 14th generation (`i915`: was there) | Firmware; from the 12th on it does not draw without |
| USB network adapters: Realtek RTL8153/8156 (`r8152`), ASIX (`ax88179_178a`, `asix`) | Modules that were in the image and that nothing loaded; firmware |

Which chip wants which file: `device/x86_64_pc/intel_pc/firmware/README.md`. The GRUB entries are called "(Intel PC)" and "(Intel PC, software rendering)" now; their ids are the old ones (`android-tm1709`), so a saved choice stays valid across the update.

## What to know before changing it

- **Nothing in Android loads a module because its hardware is there** (no udev, no `modprobe` helper for the kernel). Each has to be in `BOARD_VENDOR_KERNEL_MODULES_LOAD`; `iwlwifi` asks the kernel for `iwlmvm`, which fails silently here, so both operation modules are listed too.
- **`CONFIG_NVME_MULTIPATH` must stay off** (GKI's configuration switches it on). An SSD that says it can have several controllers (a bit in its identification that some consumer SSDs set too) becomes `/devices/virtual/nvme-subsystem/...` with it, and init's `FindNvmeDevice` (`system/core/init/devices.cpp`) accepts only a disk below `/sys/class/nvme`: no `by-name` links, no boot. Found by reading the code, before a disk showed it; a VM with an ordinary emulated disk would not have.
- **An internal SATA disk is mounted on the notebook only.** The notebook's fstab mounts its hard disk at every start, to read and to write; on another PC that would be another system's disk, repaired with `e2fsck -y`. vold leaves the line out unless the kernel command line has `androidboot.internal_disks=1` (`patches/system/vold/0003`), and GRUB adds that only where SMBIOS says the product is `TM1709`. On another PC the owner can add it in GRUB's editor (`e`, at the end of the line in the menu entry). A disk on USB is mounted everywhere, as on any Android.
- **GRUB also chooses the Vulkan driver** by the PCI number of the GPU at `00:02.0`: `intel_hasvk` for the 5th generation, Braswell and older, `intel` from the 6th on. Mesa's `intel` refuses the older ones, and init takes the one name that the command line gives.
- **Bluetooth's file is named after a pair of chips from the 12th generation on** (controller in the chipset, radio on the card): `firmware/README.md`.
- **NVMe was left out on purpose until now**, so that Android could not see an NVMe disk with other systems on it. Now it sees one and mounts nothing of it: the fstab's `voldmanaged` lines are for USB and SATA. Android's own partitions come only from the disk that GRUB started it from (`androidboot.boot_part_uuid`).
- **A driver written `=y` that depends on a module becomes `=m` without a word**: the three Intel network drivers use `PTP_1588_CLOCK`, a module.
- **The firmware's version is part of the file name and the driver asks for exact ones** (`*_UCODE_API_MAX` in `drivers/net/wireless/intel/iwlwifi/cfg/`). `tests/image/test-intel-pc-image.py` compares chips, modules, load list and files after a build.
- Many files in `/usr/lib/firmware` are links, which `zstd -d` skips without `-f` (it then writes nothing).

## What a review changed (evening of 2026-12-17)

A review of the first build (17:05 UTC) found five faults, all confirmed in the code: internal SATA disks of any PC would have been mounted and repaired; Bluetooth files for the smaller Wi-Fi cards of the 12th generation and later were missing; `card-write.sh --internal` saw only mounted partitions; the drivers of USB network adapters were in the image and never loaded; the 5th generation would have got no Vulkan driver. The second build (`disk-vda.img` 18:11 UTC, update package 18:13 UTC, `ro.build.date` Thu Dec 17 17:43:53 UTC 2026) has the fixes. Logs: `~/aosp/logs/intel-pc-2026-12-17/after-review/`.

- **As the notebook** (VM with `--sata`, which says it is a TM1709; an update over the notebook's build of 15:28 UTC): written in 335 s, up 55 s after the restart, merge 60 s, `notebook-check.py` clean (3,732 + 1,241 files), the stand-in hard disk (NTFS) mounted for Files as before, the three USB network modules loaded. This was the build of 17:53 UTC, which differs from the last one in GRUB's pattern for old GPUs only.
- **As another PC** (fresh disk on `--nvme`, with a SATA disk that has a FAT and an ext4 partition): both builds start with the entry "(Intel PC)"; the SATA disk is seen, nothing of it is mounted, and it is bit-identical after both starts.
- **GRUB's two decisions** were also run in a small GRUB of their own, with the machine names TM1709 and NUC11TNHi5 and thirteen GPU numbers. The pattern for old GPUs is compared with the kernel's list of all Intel GPUs in `test-intel-pc-image.py`; the first pattern was wrong for 16 of them (Haswell's `0Cxx`, and `0A84`, a Broxton), none of which is in a NUC.
- **How `card-write.sh` asks whether a disk is in use**: `blockdev --rereadpt` is refused by the kernel ("Device or resource busy") for a disk with a mounted partition, and also with a partition that is only held open; measured in Android. An idle disk's partitions are gone for a moment after it, so the script waits before it lists them. A real btrfs or ZFS member was not tried.
- **On the notebook** (the second build, 18:49 UTC on 2026-12-17, at the user's word; before it once more as an update in the test VM, clean): GRUB recognised it (`androidboot.internal_disks=1`, its hard disk is in Files) and chose `intel` for its GPU (`8086:5917`). The new modules are loaded and idle, with no error line; the kernel's own lines about the Bluetooth chip (`Bluetooth: hci0`) and PCIe errors (`AER`) are the ones of the boot before. First start 44 s. Nothing of the NUCs' own hardware is proven by this.
- **Bluetooth started twice in that first start, and that is a race in Android's own start** (found by a review on 2026-12-17; this note first said that all Bluetooth lines were as before). `com.android.bluetooth` ran for user 0 (pid 1193, uid 1002), was stopped at the switch to the driver's user, and started again for user 10 1.5 s later; `binder: send failed reply for transaction ... to 594:1313` at 19.66 s falls between the stop and the new start (594 is the Bluetooth HAL). The cause is in `BluetoothService.onUserStarting` (`packages/modules/Bluetooth/service/src/BluetoothService.kt`): it takes user 0 if that user is still visible at that moment, and another thread switches to user 10 at the same time. In this start it looked 1 ms after "Switching to boot user 10" and took user 0; in boot 37 2 ms after and in boot 38 47 ms after, and skipped it. Of the notebook's 24 starts with a saved kernel log two did this, this one and the SSD's first on 2026-11-17, long before these drivers; whether the drivers' loading makes it more frequent cannot be said from one start. 13 minutes later Bluetooth was on, for user 10 only, with 0 crashes; no device was connected to try it. To see it: `grep 'uid=1002,sid=u:r:bluetooth' kernel.txt` (user 10's is `uid=1001002`).
- **Not tried on hardware**: the Vulkan driver `intel_hasvk`, the USB network adapters, the added Bluetooth files.

## What was measured on the first build (17:05 UTC on 2026-12-17, `ro.build.date` 16:56:13; logs in `~/aosp/logs/intel-pc-2026-12-17/`)

- **The image**: `tests/image/test-intel-pc-image.py`: 39 chips of NUCs, each claimed by a module of the image, loaded, and with its firmware: 112 failures on the build before, 0 on this one. `/vendor/firmware` is 57 MB.
- **As an update** over the notebook's build of 15:28 UTC, in the test VM (disk on SATA): written in 330 s, booted 55 s after the restart, merge 90 s, `notebook-check.py` clean (3,712 + 1,241 files), all six new modules loaded without a message of an error and idle, speech in English and German as before.
- **From an NVMe disk** (`vm-run.sh --card FILE --nvme --net e1000e`, a fresh 64 GB disk file): Android was up less than 43 s after the kernel started, every partition from `nvme0n1`, network through the Intel card, the same with `--net igb` in the second boot. `--nvme` presents the disk as one that can have several controllers, the case of `CONFIG_NVME_MULTIPATH` above.
- **A second NVMe disk of another system** (a FAT partition and an ext4 partition named `userdata`, the name that Android looks for): seen, nothing of it mounted, bit-identical after both boots.
- **Not measured, because QEMU has no such hardware**: I225/I226, any Intel Wi-Fi or Bluetooth, the VMD controller, Intel graphics other than the notebook's.
- **`notebook-check.py` reports 20 wrong files on a freshly written disk** (10 files of `/vendor`, each twice: `i965_drv_video.so`, `libva.so`, `vainfo` and what they need). They are not missing: the codec service has its own copies inside its APEX. The ones in the build output's `vendor` folder are from builds of single modules on 2026-11-20; no product names them, so they are not in `vendor.img`, but the update package is made from the folder and has them.
- The notebook went from its build of 15:28 UTC straight to the second one. Its former NVMe SSD (`docs/hardware/tm1709/hw.txt`, PCI `04:00.0`) is no longer in it.

## The build of 12:21 UTC on 2026-12-18, as another PC (logs in `~/aosp/logs/tester-image-2026-12-18/`)

The build with the debug panel and the map card repairs (`docs/notes/notebook-debug-panel.md`, `docs/notes/car-map.md`) had only been run as an update, in the test VM and on the notebook. Before it replaced the tester's copy it was run the way a tester uses it:

- **The image**: `tests/image/test-intel-pc-image.py`: 39 chips, 0 failures.
- **A freshly written disk on NVMe** (`card-write.sh IMAGE FILE --size 64G`, `vm-run.sh --card FILE --nvme --net e1000e`): Android was up within 90 s of QEMU's start, and 41 s after a restart. No `androidboot.internal_disks` on the kernel's command line, so the entry was "(Intel PC)"; the names of all 13 partitions point to `nvme0n1` (upstream's `grub_boot_a` and `grub_boot_b` point to `vda7` and `vda8`, which do not exist there; the same on the notebook, where updates change slots without them); the network runs through `e1000e` and the gateway answers; `virgl`; no app crashed; no error line about the disk or the network card in the kernel log.
- **The debug panel stays off there**: `debug.carlauncher.debug_panel` is not set, and the home screen shows the media panel, the system monitor in the top bar and the maps app's first page in the map card.
- **`notebook-check.py`**: the same 20 "wrong" files as on the fresh disk of 2026-12-17 (the ten files of `/vendor` that the build output has and the image does not, above), 3,734 files checked, the 1,241 files of the APEX modules clean. One early abort of `surfaceflinger` in the first boot, as in the VM boots of a car build (`docs/notes/automotive.md`); the second boot's crash buffer had one native crash as well, which was not read before the disk was deleted.
- **Not repeated**: `--net igb`, a second disk of another system, a SATA disk next to it.
- **Which image a result comes from**: both have the entry "(Intel PC)". The tester's guide names the day and the checksum: 17 December, `10d8e971415b2888f727590141efad432f3721d2b48b39179d8aa5a53f5956b8`; 18 December (the tester's copy since that evening), `0f7e3d2f1becd81cb674a3830b13567382a1a3a2370ba5c94de50274b721b16a`.

## Writing it to a NUC's NVMe disk

From a live Linux system on the NUC: `sudo scripts/card-write.sh disk-vda.img /dev/nvme0n1 --internal --check`, then the same without `--check`. It erases the disk. A disk above 300 GB needs `--max-gb` too. Nothing may use the disk: no mount, no LVM, LUKS or RAID volume, and no file system or pool of several disks (the last is asked of the kernel, as root only; `--check` without `sudo` says so).

## What is not covered

- AMD processors and NVIDIA or AMD graphics (the NUC 8 "Hades Canyon" draws with AMD graphics).
- Films are decoded in hardware on the 5th to 8th generation and Gemini Lake (the VA driver i965); later ones use the processor.
- Sound over HDMI has a path in the sound service and was never heard.
- Secure Boot has to be off.
- GRUB looks for its disk among the first three only (`docs/notebook.md`).
