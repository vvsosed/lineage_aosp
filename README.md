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
| Restart | **Works with the image built on 2026-11-16: six boots in a row on the notebook, five of them restarts, all clean** (`scripts/notebook-check.py ADDRESS --restarts 5`, 08:38-09:13 that day, boots 2-7 of the rewritten card: in every boot the reader was closed to Android's USB service, the kernel log had no error line, and all 3,518 + 1,183 files were as in the build; the notebook was back on the network 140-224 s after each restart. In one of them the system server crashed once while starting, a `NullPointerException` in the framework's `WebViewZygote.getProcess`, and Android started over by itself; every file was right in that boot, so this is a fault of the software, seen once and not looked into). Every image built up to 2026-11-15 was unreliable, from the one cause of the next row. What happened on 2026-11-15, all with this one cause: at first every restart ended in a restart loop and only the first boot after writing the card worked; with the transfer limit of the next row, of three afternoon boots two were clean and one came up without Wi-Fi (garbage read for a part of `libcrypto.so` in the Wi-Fi module, `wpa_supplicant` crashed at each of its 185 starts); in the evening, with a freshly written card, the first boot was clean and the next three each restarted by themselves 64-67 s after the kernel started, with nothing in the logs, although the card held the right data (its read-only partitions were identical to the image, and a copy of the whole card, `sudo dd if=/dev/sdX bs=4M > FILE`, booted in the VM with every file right). The image was then changed to keep the system modules uncompressed (`PRODUCT_COMPRESSED_APEX := false`: nothing is unpacked to `/data`, so no module is behind the check that restarts the machine on a wrong block) and to save the kernel's last messages after a kernel crash (`/cache/bootlog/boot-N/pstore` of the following boot). With that image the first boot (23:13) was clean except for a reset of the card reader; the first restart (23:32) never finished starting: two libraries had been read as garbage, and the system server, the media server and the Wi-Fi service crashed in a loop behind the boot animation for 11 minutes, until the power button was held; the boot after that came up, with one damaged file and one damaged directory in memory that nothing happened to need. Logs and crash reports: `~/aosp/logs/tm1709-car-restart-2026-11-15-2332/`. `scripts/notebook-check.py ADDRESS` checks the boot that is running; with `--restarts N` it also restarts the notebook N times and checks each boot. The image keeps the kernel log and logcat of its last three boots on the card's `cache` partition, which is not encrypted; `scripts/card-check.py` extracts them on this PC |
| Reading the card (USB reader `14cd:1212`, USB 2.0) | **The reader returns wrong data, without any error, for a read that is in progress when a USB control request reaches it, and Android sends it such a request at every boot.** Android's USB service asks every USB device for its manufacturer, product and serial number once the system server is ready, the card reader included, and that is the moment of a boot at which the most files are being read. Measured on the notebook on 2026-11-15 with one process reading 37 files (472 MB) fresh from the card: all right when nothing else talked to the reader (twice), 5 files wrong with that request sent once every 5 seconds, 29 wrong with four a second. (Whether the kernel logged anything during those runs was not captured: the test counted with a `grep` pattern that Android's `grep` does not understand.) In the boot logs the reader's faults are at that line: the kernel reset the reader 10 ms and 17 ms from the USB service's `Added device ... Mass Storage Device` in two boots, and the Wi-Fi service died on a damaged library one second after it in a third. Android does not notice a wrong read: the system partitions are not verified, the damaged copy stays in memory until the next boot, and whatever executes it crashes; in a system module unpacked to `/data`, which is verified, it restarts the machine at once. **Fix in the image since 2026-11-16:** a start-up step (`tm1709-readerguard`, `device/xiaomi/tm1709/configs/readerguard/`) closes the USB device node of whatever USB device the system disk sits on before Android's own processes start, so the USB service cannot open it and never sends the request; the kernel's storage driver does not use that node. Checked in the VM, where the card file sits in an emulated USB reader (two boots, 2026-11-16 00:09): the step closes the node 7 s after the kernel starts, the USB service logs `usb_device_open failed` once and lists only the other USB device (it listed and queried the emulated reader at every boot before), and `notebook-check.py` finds every file right. On the notebook (card rewritten with this image, see Restart): the step closes `/dev/bus/usb/001/002` 11 s after the kernel starts, and in each of the three boots whose logs were read the USB service logged `usb_device_open failed` once and listed only the webcam, Bluetooth and the built-in card slot. The reader has a second weakness, measured earlier the same day and maybe the same fault: it returns wrong data, without reporting an error, when several files are read at the same time with its normal transfers of up to 120 KiB: whole 512-byte packets filled with one repeated value, or 120 KiB taken from 64 KiB before the address asked for. One stream of reads never failed (about 12 GiB), and neither did writes (900 MiB read back). Measured on 2026-11-15 with eight readers over all 3,519 image files (2.09 GiB per pass): 2 damaged files in 3 passes, 13 in 3 passes with the BFQ scheduler, none in 5 passes once transfers were limited to 32 KiB. The image therefore also sets `usb-storage.quirks=14cd:1212:m` (at most 32 KiB per transfer; that test ran about 20 % slower). The card itself is good (full write and read-back test on the PC). Another card reader would make both measures unnecessary. Test tools: `~/aosp/logs/tm1709-car-restart-2026-11-15-2332/tools/` (requests during a read) and `~/aosp/logs/tm1709-car-first-boot-2026-11-15/tools/` (many readers) |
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
| Notebook image | Built: 12 minutes after the VM image (the compiled code is shared). Rebuilt on 2026-11-15 with the boot log service and the card reader setting (5 minutes), that evening with the map card fix and the launcher setting for the map (8 minutes), and at 22:45 with uncompressed system modules and the crash record of the boot log (7 minutes; the system partition grew from 1,393 to 1,594 MiB), and on 2026-11-16 at 00:08 with the step that keeps Android's USB service away from the card reader (7 minutes; on the notebook's card since the morning of 2026-11-16). The PC image `tm1709/disk-vda.img` has not been rebuilt and has none of these yet |
| Notebook image in the VM (`--card`) | Done: boots in 2-3.5 minutes from an emulated card reader with the same checks passing; `/data` is the card's own partition (23 GB). A restart works (41 s), and the boot logs of both boots can be read back with `card-check.py`, also after a power cut. The image of 22:45 on 2026-11-15: first boot in 41 s (nothing to unpack), no module behind verity (`dmctl list devices`), `notebook-check.py localhost` clean on the first and the third boot (3,516 + 1,183 files), and after a kernel panic made on purpose (`echo c > /proc/sysrq-trigger`) the VM restarted and the next boot had the panic's trace in `/cache/bootlog/boot-2/pstore`. The image of 00:08 on 2026-11-16: first boot in 30 s and a restart, the emulated reader's device node closed in both and skipped by Android's USB service, `notebook-check.py localhost` clean in both (3,518 + 1,183 files) |
| Notebook image on the notebook | First boot done on 2026-11-15 (6 minutes): the car launcher is on screen for the user "Driver", drawn by the Intel GPU, with `android.hardware.type.automotive`, `car_service` and the vehicle properties present. Three later boots completed, one of them without Wi-Fi because of a damaged read from the card; see the notebook's hardware table above |
| Google Maps and microG in the image; shared storage fix | Built for both on 2026-11-16 (VM: 8.5 minutes for the apps and 4 more for the fix; notebook: 9 minutes; the product partition grew from 517 to 988 MiB, the disk images keep their sizes). Checked in the VM with empty user data, the VM image and the notebook image from a card file: Google Maps is in the map card at the first boot and after a restart, and `notebook-check.py localhost` is clean. On the notebook's card since that afternoon (the image built at 12:15 UTC): `notebook-check.py` is clean and the apps are there, but Android closed Google Maps at start-up in both boots and the map card stayed red until `scripts/car-map.sh` was run (next row). See "Google Maps, with microG" below |
| Map card starts its app again; longer time limits on the notebook | Built for both car images on 2026-11-16 (notebook image 15:18 UTC, VM image 15:24 UTC; 3 to 9 minutes each). Three changes: the launcher starts the map again when its app has died, Android's time limits are six times the default on the notebook (twice on any car build), and Android's wait for its storage service follows that factor. Checked in the VM with the notebook image booted from a card file limited to the card reader's speed (8 MB/s): in two restarts the map was in the card after one start, nothing was closed, shared storage was mounted at the first attempt, and `notebook-check.py localhost` is clean. The VM image: map in the card at first boot, back 2 s after `kill -9`. **Not on the notebook yet**: its card has the image of 12:15 UTC. See the first of the known problems under "Android Automotive" |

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

An image built with Google Maps (next section) has its map in the card already. On such an image, or where Google Maps was installed by hand, the script installs nothing: it only looks after the card (it restarts Google Maps and the launcher when the card is white or red) and names the command that hands the card to Organic Maps instead.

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

What the script does: it installs the app, switches on the launcher setting that names it (`CarLauncherMapOverlayLocal`, part of images built since 2026-11-15, otherwise installed from the build output), and disables AOSP's placeholder for the Driver, because the launcher uses that setting only while Android knows no maps app. On an image built before the multi-window fix it also sets `enable_freeform_support` and asks for one restart. All of this is kept in Android's data: run the script again after the card was rewritten or the VM recreated. Run with everything already in place, it installs and restarts nothing and only reports the state, with one exception: when it finds the app's window outside the card (see below), it restarts the app and the launcher, which puts the map back.

The map lives in the card only; there is no full-screen map. Its icon in the bar at the bottom shows the home screen. **Do not tap its icon in the list of all apps**: that takes the app's window out of the card and leaves it behind the home screen, and the card stays white (see the known problems below). `scripts/car-map.sh ADDRESS` puts it back.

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
| Notebook image built at 15:18 UTC (launcher, time limits, storage wait), in the VM from a card file limited to 8 MB/s | Two restarts at that limit, about 3 minutes each (the first boot, without the limit, took 53 s): Maps started once, first screen 30 s after its process start, nothing closed, shared storage mounted at the first attempt (33 s and 14 s after the service was bound; the limit used to be 20 s). `scripts/notebook-check.py localhost`: 3,528 + 1,183 files, none wrong, "not responding since boot: none". A first boot at that limit was done with the build before this one (14:51 UTC, without the storage change): 7.5 minutes, Maps in the card after one start, nothing closed. Not on the notebook's card yet |

The apps are not compiled during the build; Android verifies them at the first boot (`pm art dump`: `status=verify`, `reason=first-boot`). In the VM Maps was on screen 0.7 s after its start at the second boot; how long its first start takes on the notebook's card is not known (49 s when it was installed by hand).

What Google Maps can do here was looked at earlier the same day, with the same three files installed by hand on images without them (`adb install` for the two microG files, `pm grant` of microG's permissions for users 0 and 10, `adb install -g` for Maps). That is still the way for an image built without the files, such as the one on the notebook's card now:

| Checked on 2026-11-16, apps installed by hand | Result |
|---|---|
| VM: microG Settings → Self-Check | "System spoofs signature" is ticked, and so are the four checks of the two installed packages. "microG Services Framework installed" is not: that third package is not in the release and Maps did not need it |
| VM: Google Maps full-screen, no Google account (Skip) | Map, search with place details and photos, a route with live traffic |
| VM: position | With a test GPS position (`su 0 cmd location providers add-test-provider gps`, then `set-test-provider-enabled gps true` and `set-test-provider-location gps --location LAT,LON`) the blue dot is there and turn-by-turn navigation starts |
| VM: restart, image without the storage fix | microG and Maps are still there, and **the card is red**: Maps keeps its map cache on shared storage (`/storage/emulated/10/Android/data/com.google.android.apps.maps/cache/`), has no setting for it, and was killed by the storage reset ten seconds after start-up. Opening any app and returning brings the map back. Images built since that afternoon have no such reset (known problems below) |
| VM: Maps icon in the list of all apps | Blanks the card (white) and shows no full-screen map, as with Organic Maps. `am force-stop --user 10` of `com.google.android.apps.maps` and of `com.android.car.carlauncher` repairs it, and since that afternoon `scripts/car-map.sh ADDRESS` does that |
| Notebook: the same three installs over Wi-Fi (the 292 MB Maps file took 91 s), then `am force-stop --user 10` of both map apps and of the launcher | Google Maps is in the map card, drawn by the Intel GPU. Its first start took 49 s, and it was killed once right after its first screen: "not responding" to a tap for 10 s, its main thread waiting in `fsync` while the card was still busy with the install (the card turned red). Started again it came up at once and stayed. A restart of the notebook with Google Maps in the card was not checked |

Not tried: signing in to a Google account, and a position without GPS. The notebook has no GPS, so Maps shows no blue dot there; microG can find a position from the Wi-Fi networks around through an online service, which is off until switched on (microG Settings → Location → Wi-Fi location → Request from online service; it sends the list of nearby networks to that service). Screenshots and logs: `~/aosp/logs/car-googlemaps-2026-11-16/`.

Known problems of the Automotive builds:

- **Settings → Sound crashes.** The car Settings app asks CarService for the audio output of the "audio zone", which CarService only answers with car-style audio routing switched on. These builds use Android's ordinary routing to the sound card. CarService does accept a car audio configuration that routes to a built-in speaker, which would be the fix; that has not been tried.
- **The notebook's hardware state is the same as in the PC build** (table above): battery level, screen brightness and the webcam do not work yet.
- **Radio shows made-up stations** (AOSP's reference radio HAL).
- **AOSP has no maps app**, only a placeholder that says "No maps application installed". An image built with the Google Maps files has Google Maps in the map card of the home screen; for any other image `scripts/car-map.sh` installs Organic Maps and puts it there. Both are described above.
- **On the notebook the map card is red after a start-up, with the image that is on its card now (built 12:15 UTC on 2026-11-16). Fixed in the image built at 15:18 UTC, which has not been written to the card yet.** A red card means that the app in it died. Android gives an app a fixed time to start, 30 s on a car build, and a car build closes an app that misses it without asking. The notebook reads its system from a card at about 8 MB/s, and while everything else starts, Google Maps does not get ready in 30 s: `ANR in com.google.android.apps.maps ... failed to complete startup` in both boots of that image, with the processor waiting for the card 69-76% of the time. microG and Android's media process were closed the same way. AOSP's launcher starts the map again only on a "user" build; on this project's "userdebug" builds it paints the card red and leaves it. Until the card is rewritten, `scripts/car-map.sh ADDRESS` brings the map back (it restarts the launcher), and so does opening any app and returning. The new image changes three things:
  - **The launcher starts the map again itself** (`patches/packages/apps/Car/Launcher/`): 2 s after the app died, and with a growing pause (4, 8, ... 30 s) if it keeps dying. After a kill at start-up Android removes the first new start at once and the second one stays, which costs 6 s. `adb shell setprop debug.carlauncher.map_stays_dead 1` and `adb shell am force-stop --user 10 com.android.car.carlauncher` give the red card back, for looking into an app that keeps dying.
  - **Android's time limits are six times the default on the notebook**, where a car build's are twice (`ro.hw_timeout_multiplier=6` in `device/xiaomi/tm1709/device.mk`, and a one-line patch in `patches/packages/services/Car/` that lets a device replace the car product's value): 90 s to start, 30 s to answer a touch. The price: an app that really hangs is closed after 30 s instead of 10. The VM's car image keeps the factor 2.
  - **Android's wait for its storage service follows that factor** (`patches/frameworks/base/0002-...`; it was a fixed 20 s). In the VM at the card reader's speed the service did not start within 20 s in two restarts of two. Shared storage was then unmounted and mounted again, as in the fault described further down, and in the second restart that closed Maps three seconds after it had appeared (the patched launcher had it back 2.5 s later). The notebook did not show this in its two boots.

  All of it was checked in the VM only, with the notebook image booted from a card file that QEMU limits to 8 MB/s (the command is in `CLAUDE.md`). At that speed Maps shows its first screen 30 s after its start in a restart, and the storage service needed up to 33 s. At a quarter of that speed (2 MB/s, empty cache) Maps needs 80 s: with the old limit it is closed after 37 s and the patched launcher has it running 74 s after the first start; with the new limit it is not closed. **How the notebook itself behaves is not known until the image is on its card.** `scripts/notebook-check.py ADDRESS` now lists every process that Android declared "not responding" since the boot.
- **The map card of the home screen is blank (white) with an image built before the evening of 2026-11-15**, which is what the notebook's card held until it was rewritten that evening with the rebuilt `tm1709_car/disk-vda.img` (20:46). The launcher shows the maps app in a window embedded in the home screen, and Android had multi-window switched off, because the car products declared none of the features that enable it. `aosp_car.mk` now declares one, as AOSP's car emulator does. For an older image, `adb shell settings put global enable_freeform_support 1` and a restart have the same effect (`car-map.sh` does this by itself; checked in the VM only).
- **Tapping Home while the home screen is already showing blanks the map card** (white), with the placeholder as well as with a map. Opening any app and returning brings it back; tapping Home again does not. Seen in the VM with both images on 2026-11-15. The cause was read from the code, not measured: Android hides the embedded window when the home screen is started again, the launcher then asks for it to be shown, and the window manager's shell ignores the request because its own record still says "visible" (`TaskViewTransitions.setTaskViewVisible`). That is AOSP code; nothing in this project changes it.
- **Tapping the map app's icon in the list of all apps blanks the map card** (white), and it stays white. The launcher keeps the app in a window embedded in the home screen. A start from the list of all apps takes over the full-screen mode of that list (`TaskLaunchParamsModifier: inherit-from-source=fullscreen` in the log), so the app's window becomes a full-screen one; the launcher at once comes in front of it, as it does whenever the map app is started, and its card no longer has a window to show. Opening another app and returning does not bring it back, nor does the app's icon in the bar. Restarting the app and the launcher does, and `scripts/car-map.sh ADDRESS` does that when it finds the window outside the card (or restart Android). The icon in the bar at the bottom is harmless: a start from there keeps the window's mode. This is what blanked the card on the notebook on the evening of 2026-11-15; reproduced and repaired in the VM the same evening (`~/aosp/logs/car-map-card-2026-11-15/vm-card-white-after-app-list-tap.png`, `vm-card-repaired-by-script.png`).
- **Fixed in images built since the afternoon of 2026-11-16, which the notebook's card has had since that afternoon; in older images Android unmounts shared storage once, about ten seconds after every start-up, and kills every app that has files open there.** On a car build the system user (user 0) has no screen. LineageOS changed the moment at which Android looks up its storage service from "user 0 is unlocked" (AOSP) to "the first full user is unlocked" (commit `3b74ebcb4ed0` in its `frameworks/base`, so that another user can be unlocked before the system user), and a system user without a screen is not a full user. Its shared storage is still mounted right after it is unlocked; that mount found no service and failed at every boot ("Failed to mount volume VolumeInfo{emulated;0}", "Scheduling reset in 10s" in logcat), and the reset that follows takes the Driver's shared storage (`/storage/emulated/10`) away for a moment. An app started by hand later is not affected. An app in the map card is started at boot: Organic Maps with its maps on shared storage (the app's default) and Google Maps (always) were killed at every boot and the card turned red, the launcher's sign for "the map crashed"; it comes back after opening any app and returning. The fix is this project's first change to the source tree itself, `patches/frameworks/base/0001-storage-ready-for-headless-system-user.patch`: the lookup also happens for the system user when it has the storage service. `build-aosp.sh` applies it and `sync.sh` takes it out again. With it the log has "Mounted volume VolumeInfo{emulated;0}" at the first attempt and no reset (VM image and notebook image in the VM, first boot and restart).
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
| `scripts/notebook-check.py` | Notebook: checks the running Android over adb: card reader setting, whether the reader is closed to Android's USB service, kernel log, processes that crashed or were declared "not responding" since the boot, crashes, and every system file and every file inside the mounted modules against the build output. Can restart the notebook N times and check each boot |
| `device/xiaomi/tm1709/configs/bootlog/` | Notebook: service that keeps the kernel log and logcat of the last three boots in `/cache/bootlog`, and the kernel's last messages of a boot that ended in a kernel crash |
| `device/xiaomi/tm1709/configs/readerguard/` | Notebook: start-up step that closes the USB device node of the card reader the system runs from, so that Android's USB service never sends it a request (see "Reading the card") |
| `scripts/notebook-firmware.sh` | Notebook: copies the Bluetooth and graphics firmware from this PC into the device configuration |
| `scripts/car-map.sh` | Android Automotive: installs Organic Maps on a running build (VM or notebook) and puts it into the map card of the home screen. Where Google Maps has the card, it only repairs a white or red card |
| `device/xiaomi/tm1709/` | Notebook: device configuration, layered on LineageOS's `virtio_x86_64` device; copied into the source tree by the build scripts |
| `device/local/products/aosp_car.mk` | Android Automotive: what both car products inherit in place of AOSP's PC/tablet base, with the reasons for each setting |
| `device/local/products/rro/` | Android Automotive: this project's CarService settings (no demo "user notice" at first start), and the launcher setting that puts Organic Maps into the map card |
| `device/local/virtio_x86_64_car/`, `device/xiaomi/tm1709_car/` | Android Automotive: the two car devices, each a thin layer over the PC device |
| `device/local/apps/google/` | Android Automotive: the definitions that make microG and Google Maps preinstalled apps, with their permissions. The APK files stay in `~/aosp/apps/`; the build copies both into the source tree when the files are there |
| `device/local/products/BoardConfigLocalApps.mk` | Android Automotive: the one board setting those apps need (microG's native libraries are installed next to its APK as plain files) |
| `patches/` | Changes to the source tree itself (four so far), one file per change with its reason at the top, under the path of the repository it applies to. Applied by `build-aosp.sh`, taken out by `sync.sh` before it runs `repo sync`. A patch can be edited or removed here: the build keeps a copy of what it applied in the source tree (`.project-patches`) and takes the old version out first |
| `docs/hardware/tm1709/` | Notebook: hardware inventory and the script that collected it |
| `docs/lineageos-x86_64-qemu.md` | The procedure that worked, in detail: commands under each script, problems and their causes, measured times and sizes |

## Sources

- LineageOS wiki, "Building and installing for libvirt QEMU virtual machine": https://wiki.lineageos.org/libvirt-qemu
- Device trees (branch `lineage-24.0`): https://github.com/LineageOS/android_device_virt_virtio_x86_64, https://github.com/LineageOS/android_device_virt_virtio-common, https://github.com/LineageOS/android_device_virt_virt-common, https://github.com/LineageOS/android_device_mainline_common
- Community QEMU launcher for the same disk images: https://github.com/jqssun/android-lineage-qemu
