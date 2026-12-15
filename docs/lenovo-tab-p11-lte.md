# LineageOS 24.0 on the Lenovo Tab P11 LTE (TB-J606L)

`lineage_J606L`: LineageOS 24.0 (Android 17), userdebug, for the Lenovo Tab P11 LTE, with
the vendor files of Lenovo's last firmware, S320435 (Android 11, March 2025). The device
folder is `device/arm64_tablet/J606L/` of this project, built on LineageOS's Fxtec Pro1-X
(`device/fxtec/pro1x`, lineage-24.0, the same SM6115 chip) and on the LineageOS 23.2 port
for the Wi-Fi model, TB-J606F; the kernel is `kernel/lenovo/sm6115` (4.19.325, built with
the system); the device trees are Lenovo's own, taken from S320435's `boot.img` and
`dtbo.img`. The design: `docs/superpowers/specs/2026-11-29-lenovo-tab-p11-lte-design.md`.

## The pieces on this PC

| What | Where | Made by |
|---|---|---|
| S320435's images, unchanged, with `SHA256SUMS` | `~/aosp/tab/S320435/images/` | `scripts/tab-firmware.sh ZIP` (host) |
| Lenovo's files for the build (1,022) and the stock DTB/DTBO | `$AOSP_SRC/vendor/lenovo/J606L/` | `scripts/container.sh scripts/tab-extract.sh` |
| The build | `~/aosp/out/target/product/J606L/` | `AOSP_DEVICE=J606L PRODUCT_PREFIX=lineage BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh` |
| A copy of the tablet's `persist`, `modemst1`, `modemst2`, `fsg`, `fsc` (2026-11-29) | `/media/SosedData2/Documents/Lenovo Backup/partitions-2026-11-29/` | read over adb as root before anything was written |

None of it goes into git: the files are Lenovo's, and the partition copy holds the IMEI.

## Install

The tablet's bootloader is unlocked (2026-11-28). Connect it to a USB port of the
motherboard, start it in Android with USB debugging allowed for this PC, then:

```bash
scripts/tab-flash.sh ~/aosp/out/target/product/J606L          # prints what it would do
scripts/tab-flash.sh --yes ~/aosp/out/target/product/J606L    # does it
```

It refuses unless there is exactly one J606L on adb (or, with the tablet already in the
bootloader, `TAB_SERIAL` names it and it is the only fastboot device), the battery is at
50 % or more (`dumpsys battery`; in the bootloader 3,800 mV from `getvar battery-voltage`),
`getvar unlocked` says yes, and the image directory is a J606L build. Then it does what
the stock restore of 2026-11-28 did, with this build's images, slot a only:

- bootloader: `boot_a`, `dtbo_a`, `vbmeta_a` (`--disable-verity --disable-verification`),
  `vbmeta_system_a`, `recovery_a`, `set_active a`, `reboot fastboot`;
- fastbootd: `system_a`, `system_ext_a`, `product_a`, `vendor_a`, **`-w`**, `reboot`.

**`-w` erases everything on the tablet** (user data and the encryption metadata); the first
boot formats `/data`. Nothing else is written: not the modem, DSP or Bluetooth firmware
(slot a keeps S320435's), not `lenovocust`, and never `persist`, `modemst1`, `modemst2`,
`fsg` or `fsc`. Slot b is not touched (it holds S320421's boot chain and firmware and empty
logical partitions).

Then, read only:

```bash
scripts/tab-check.sh     # boot, encryption, GPU, touch and pen, Wi-Fi, sound card, battery,
                         # cameras, SELinux, crashes: one line each, ok or PROBLEM
```

## Apps: microG in the image, five apps by script (since 2026-11-30)

The user asked for Aurora Store, Google Maps, YouTube, VLC and Firefox. Maps and YouTube need
Google's services; microG stands in for them, as in the notebook's car image. Design and plan:
`docs/superpowers/specs/2026-11-30-tablet-apps-design.md`,
`docs/superpowers/plans/2026-11-30-tablet-apps.md`.

- **microG Services and Companion are part of the image** (`/product/app`), with their arm64
  libraries beside the APK (Android does not unpack a system app's libraries), the default
  permissions (location, notifications, ...) and the battery-saving exemption of
  `device/shared/apps/google`. `install_project_apps` puts them into the tree for every build
  **when all three of microG's two files and the Google Maps file are in `~/aosp/apps`**
  (the notebook's car image needs Maps); with one missing the tablet's build stops with an
  error (`device/arm64_tablet/J606L/microg.mk`), because an image without microG would leave the
  installed Maps and YouTube without Google's services. Google's signature is granted although `ro.debuggable` is 0: LineageOS's
  `MicrogUtils` asks the native `isDebuggable()`, which the userdebug build compiles in.
  microG is the network and fused location provider, without an online service (as on the
  notebook: neither of its built-in services knew the area there); the tablet has GPS.
- **The five apps are ordinary apps**, installed by `scripts/tab-apps.sh` (host side) from
  `~/aosp/apps/<app>/`, each folder with a `SHA256SUMS`; never in git:

  | Folder | App | From | Certificate SHA-256 (pinned in the script) | Checked against |
  |---|---|---|---|---|
  | `aurora` | Aurora Store 4.8.5 | its GitLab releases | `4c626157…280f` | its README; 4.8.4 the same |
  | `googlemaps` | Google Maps 26.45.01 | APKMirror (universal) | `f0fd6c5b…db83` | Google's certificate, the original signer of its lineage |
  | `youtube` | YouTube 21.47.483 | APKMirror (the single "universal nodpi" APK) | `3d7a1223…994a` | Google's YouTube certificate; the file's checksum = the mirror's |
  | `vlc` | VLC 3.7.1 arm64-v8a | get.videolan.org | `c8768d2c…f68e` | 3.6.5 the same; checksum = VideoLAN's `.sha256` |
  | `firefox` | Firefox 161.0 arm64-v8a | archive.mozilla.org | `a78b62a5…9b04` | `accounts.firefox.com/.well-known/assetlinks.json` |

  F-Droid cannot confirm Aurora Store's or VLC's certificate: it builds both and signs them
  with its own keys.

```bash
scripts/tab-apps.sh --dry-run    # every check, nothing installed
scripts/tab-apps.sh              # adb install -r of what is newer than the tablet's copy
```

Per app it takes the newest `*.apk` by version sort and installs it only when its checksum is
in `SHA256SUMS`, its package is the app's and one of its signing certificates has the pinned
SHA-256 (the verified signers come from `scripts/apk-signers.java`, which runs the build's
apksig; `apksigner verify --print-certs` is not parsed, because its text also prints the
certificate's subject, which the APK's maker chooses and which may hold a line break: a
forged APK with a made-up "SHA-256 digest" line in its subject passed the first version);
an app whose installed version is the same or newer is left alone (Aurora Store
updates them on the tablet). Nothing is uninstalled or cleared, so a run after a factory reset
or with newer files is safe. One line per app (`installed`, `up to date`, `REFUSED: ...`,
`FAILED: ...`); the exit code is the number refused or failed. It chooses the one J606L on adb
(the user's phone may be on adb too) or `TAB_SERIAL`, which must be a J606L; the serial is not
printed. A new file: put it into its folder, check its certificates (`java -cp
~/aosp/out/host/linux-x86/framework/apksigner.jar scripts/apk-signers.java FILE`), then
`sha256sum *.apk > SHA256SUMS` there. **The `googlemaps` folder also feeds the notebook's car
image**: put only a "universal" Maps file there (x86_64 and arm64).

Maps and YouTube are not system apps here, so they ask for location and notifications at
their first start. Tests (outside git): `tests/tablet/apps/`
(`test-install-project-apps.sh`, run in the container: `unzip` is there only;
`test-microg-image.sh` on the build output; `test-microg-mk.sh`; `test-tab-apps.sh` with a
stand-in adb; `test-tab-apps-real-signers.sh` with the real tools and a forged APK;
`microgcheck.sh` and `appstart.sh` on the tablet).

## Video and sound formats: FFmpeg codec service (since 2026-11-30)

The user's Xvid films (MPEG-4 Part 2, Advanced Simple, B-frames; AC-3 5.1 in AVI) played
slowly and jerkily in VLC: with hardware acceleration on "Automatic" VLC hands the video to
Android, Android's own MPEG-4 decoder has no B-frames, and Qualcomm's hardware decodes only
H.264, HEVC and VP9. Since the build of 14:21 UTC on 2026-11-30 (on the tablet since 14:37 UTC)
the tablet has LineageOS's FFmpeg Codec2 service, as the notebook has (design and plan:
`docs/superpowers/specs/2026-11-30-tablet-ffmpeg-codecs-design.md`,
`docs/superpowers/plans/2026-11-30-tablet-ffmpeg-codecs.md`):

- `device.mk`: the vendor APEX `com.android.hardware.media.c2.ffmpeg` (`external/ffmpeg_codec2`
  with the notebook's patches; on arm64 FFmpeg is LineageOS's own aarch64 build, NEON, no
  hardware acceleration) and `media.c2.hal.selection=aidl`.
- **Why the property**: the vendor is from Android 10 (`ro.vendor.api_level` 29), and Android 17
  talks to Codec2 stores in AIDL on such a vendor only with that property
  (`frameworks/av/media/codec2/hal/common/HalSelection.cpp`); the FFmpeg service is AIDL only.
  Android's own software store answers both ways, so all of Android's software codecs now go the
  AIDL way; Qualcomm's OMX codecs are not affected.
- **Which components Android lists**: only those named both by the store and by
  `/product/etc/media_codecs_c2.xml` (`configs/media/media_codecs_ffmpeg_c2.xml`): Xvid/DivX,
  MPEG-2, AC-3, ALAC and MP2, each marked software. The store's H.264, HEVC, VP8, VP9, AV1,
  H.263, AAC, MP3, FLAC and Vorbis stay unlisted: the store ranks its components 0x110, ahead of
  Android's own (0x200), so a listed one would take its format from Android's decoder;
  Qualcomm's hardware decoders rank 0x100 (`OmxInfoBuilder.cpp`) and would stay first for
  H.264, HEVC and VP9 even then. In `/product`, because the family's own list module installs
  `vendor/etc/media_codecs_c2.xml` for every product.
- Measured on the tablet (tests outside git in `tests/tablet/ffmpeg/`, results
  next to them): the 66 codecs of before plus exactly the five (with their `OMX.ffmpeg.*` aliases);
  `OMX.qcom.*` still first for H.264, HEVC and VP9, `c2.ffmpeg.mpeg4.decoder` first for MPEG-4; an
  Xvid test clip with B-frames: 240 of 240 pictures in order, with the file's timestamps and with
  an AVI's (Android's own decoder: 239 out of order); after a seek in the middle (flush, then the
  key frame before 70 % of the clip) every picture in order and its time within 1 ms of its
  frame number's, for Xvid with the file's timestamps, real Xvid (libxvid, closed groups of
  pictures like the user's films) with an AVI's, and MPEG-2 in a transport stream; MPEG-2 in
  order; AC-3 5.1 and MP2 decoded, and ALAC from an MP4 (the format the notebook's first build
  got wrong); Android's MP3 and AAC decoders, its AAC encoder (the first in the list, which the
  camera takes for sound), its H.264 and VP8 decoders and both H.264 encoders (Qualcomm's,
  which the camera takes for the picture, and Android's) work as before, H.264's output
  bit-identical; `android.media.MediaPlayer`, which decodes in mediaserver (and mediaserver no
  longer sets up its HIDL thread pool once AIDL is selected, `main_mediaserver.cpp`), played an
  H.264 clip with Qualcomm's decoder (150 of 150 pictures) and an MP3 to its end; no crash of
  the service, no SELinux refusal for it. The user's
  playback: VLC on `c2.ffmpeg.mpeg4.decoder` with no late picture, Gallery on
  `c2.ffmpeg.mpeg4.decoder` and `c2.ffmpeg.ac3.decoder` with sound, YouTube on Qualcomm's VP9.
- **The way back** without the service: `~/aosp/tab/rollback-20261130/` holds the nine slot-a
  images of the build output before it (with `SHA256SUMS`); write all nine. That set was never
  booted as a whole: the tablet then ran its `vendor` of 10:45 UTC (the same files but for the
  `build.prop` dates and one library's build ID) and the install's `dtbo` and `vbmeta`. Setting
  the property back by hand would need root (only the debug boot image gives it) and would last
  until the next boot.
- **Known limit, measured**: an MPEG-4 Part 2 file with open groups of pictures (B-frames right
  after a key frame that refer back to the frame before it; FFmpeg's own `mpeg4` encoder makes
  them, real Xvid does not by default) in an AVI played in Gallery: after a seek FFmpeg drops
  those B-frames (their earlier reference is gone), their timestamps stay unused, and every
  later picture takes one two frames early: the picture runs 83 ms ahead of the sound until the
  next seek. Media3 stamps AVI chunks by their place in the file, so only this pairing has it
  (the same code runs on the notebook). Not fixed. The user's two films have closed groups.
- Not done: DivX 3, E-AC-3, DTS, TrueHD (FFmpeg has them, the list does not name them); raw
  `.ac3` files (no Android extractor reads them).

## Android Automotive variant: `lineage_J606L_car` (since 2026-12-01)

The user on 2026-12-01: "Now lets develop AAOS firmware variant for the Lenovo tablet", then
"keep all related to the tablets phone part. I want to save code related to the tablets phone
firmware and create yet one automotive". So a second product beside the tablet's, not instead
of it: `device/arm64_tablet/J606L_car/` (product `lineage_J606L_car.mk`, `BoardConfig.mk`, idc files,
default permissions), output `out/target/product/J606L_car/`. The tablet's product and its
configuration are unchanged (its product variables were dumped before and after: identical);
`device/arm64_tablet/J606L/device.mk` only leaves `tablet_core_hardware.xml` out of a car product.

```bash
AOSP_DEVICE=J606L_car BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh
scripts/tab-flash.sh ~/aosp/out/target/product/J606L_car         # prints; --yes ERASES the tablet
```

What it is: the tablet's `device.mk` (kernel, Lenovo's vendor files, display, sound, cameras,
the LTE modem and telephony, microG, the FFmpeg codecs) under AOSP's car interface, built the
way LineageOS builds its car product for the Pixel Tablet (`device/google_car/tangorpro_car`):

- `vendor/lineage/config/common_car.mk` (LineageOS's `common.mk` and `device/lineage/car`), AOSP's
  car product in four parts (`packages/services/Car/car_product/build/car_*.mk`), and the phone
  part: `telephony_vendor.mk` (the car makefiles add telephony's other parts themselves) and
  LineageOS's `telephony.mk` (APN list, SIM toolkit, mobile data off until switched on);
- the reference Vehicle HAL (a parked car with made-up values; no connection to a real car), the
  audio control HAL and the broadcast radio HAL (made-up stations; the Radio app crashes without
  one), from `device/lineage/car/lineage_car_vendor.mk` with their SELinux rules;
- the car's feature list `car_core_hardware.xml` in place of the tablet's, the multi-window
  feature for the home screen's map card, Google Maps in that card, this project's CarService
  overlay, and the battery level in the top bar (`debug.systembar.battery=1`); the project's car
  patches (storage of the headless system user, power menu, map card, Files app) apply as on the
  notebook;
- **landscape for good**: the panel is a portrait one (1200x2000); the display is turned a
  quarter turn (`ro.surface_flinger.primary_display_orientation=ORIENTATION_90`, 2000x1200, the
  way the tablet lay at `ROTATION_90`), and the touch screen and the pen with it
  (`configs/idc/NVTCapacitive{TouchScreen,Pen}.idc`: `touch.orientation = ORIENTATION_90`; the
  two values must match; the Pixel Tablet's car product uses 270 for both);
- the tablet's identity: model "Lenovo TB-J606L", Lenovo's stock fingerprint, device name J606L
  in every partition, so that `tab-flash.sh`, `tab-check.sh` and `tab-apps.sh` take it as it is
  and microG's device check sees what it saw on the tablet.

**What the first build lacked, found by the build-output check and not by the configuration
check** (`tests/tablet/car/test-car-image.sh`, 65 checks; `test-car-config.sh`,
42 checks on the product variables, with the tablet's dump compared to the one before the change):

| Missing | Why | Fix |
|---|---|---|
| All 180 lines of `vendor.prop` (audio features, radio, Bluetooth offload, `ro.hardware.egl=adreno`, ...), `odm.prop`, `product.prop`, `system_ext.prop`, and `require board=bengal` in `android-info.txt` | The build reads these files from the folder of the board configuration (`TARGET_DEVICE_DIR`), which is `J606L_car`, and does without when there are none | `BoardConfig.mk` names the tablet's files (`TARGET_VENDOR_PROP` and the others, `TARGET_BOARD_INFO_FILE`) |
| Camera app, Gallery, Recorder, the charger animation | LineageOS adds them in `common_mobile.mk` and `common_mobile_full.mk`, which the car's `common_car.mk` does not inherit | Added to the product; the apps hold their runtime permissions from the first start (`configs/default-permissions`, as on the notebook's car image) |
| Lenovo's names on the system partition | `car_generic_system.mk` sets them to `Android`, `car_generic`, `generic` | `PRODUCT_SYSTEM_*` in the product file |
| A default notification sound (found by a code review, build of 14:00 UTC): the Driver's was empty | AOSP's `car_product.mk` names `Tethys.ogg`, which LineageOS's sound set lacks; the tablet gets `Argon.ogg` from `common_mobile.mk` | `ro.config.notification_sound=Argon.ogg` in the product; the check now looks for the file of each default sound. On a tablet set up before, the sound is set at the next media scan (`notification_sound_set` was never written) |
| Network location (the same review) | Declared by `tablet_core_hardware.xml`, not by `car_core_hardware.xml`; microG provides it all the same | `configs/permissions/android.hardware.location.network.xml` (`frameworks/native` has no file for it alone) |
| The Lenovo pen's input file turned with the display (the same review; not tried, no pen) | The tablet's `Vendor_beef_Product_dead.idc` has no `touch.orientation` | The car's own copy, listed before the line that inherits the tablet's `device.mk` (the first copy of a path wins) |

The check now compares the vendor partition file by file with the tablet build's (2,038 files:
equal, but the build's property files, the SELinux files, whose context files keep every
tablet line, and 32 kernel modules built outside the kernel tree, whose code is identical and
whose difference is the path to the kernel source written into them), and every property of
the tablet's build after init's load order (equal but six that the car changes on purpose: the
device type, two sounds, two LineageOS phone settings, `ro.lineage.device`). It leaves out
`handheld_core_hardware.xml` and `tablet_core_hardware.xml`, which the car's list replaces.

Kept on purpose:

- **Bluetooth**: AOSP's car properties add the car's roles (music from a phone, hands-free
  for a phone, its phone book and messages) to the tablet's own ones (sound to headphones);
  the stack runs both directions of A2DP together.
- Not in the car product: LineageOS's phone apps that the car has its own for (launcher,
  Settings, dialer, keyboard, music player, Files), and Etar, Camelot, Twelve, Seedvault,
  LineageParts.

Sizes: `system`, `system_ext`, `product` and `vendor` 3.2 GB of the 6.0 GiB that `super` holds
per slot (the tablet build: 2.8 GB). Build times on this PC: 60 minutes the first build, 8-15
minutes after a change of the product or the board.

**Installed on 2026-12-01** (the user: "Install, no copy": with the erase, without copying the
files in Download). A car build cannot use the tablet's user data, so the install is
`tab-flash.sh --yes` with its `-w`: it erased the apps, microG's setup and Download. The way back
to the tablet build is `tab-flash.sh --yes ~/aosp/out/target/product/J606L`, again with an erase
(the script names the product of the image and, found in Android, the one the tablet runs).
**Never install the other product's update package** (the build's `lineage-*.zip` or `-ota.zip`,
from recovery or LineageOS's updater): recovery checks a full package only by its `pre-device`
against its own `ro.product.device` (`bootable/recovery/install/install.cpp`), and both products
say J606L (`TARGET_OTA_ASSERT_DEVICE`, `DeviceName`), so it would take the package and keep the
user data. Telling them apart there would need a device name of the car's own in its recovery
and fastbootd, which the recovery's property file (built from the partitions' `build.prop`
files) has no hook for; not done. `ro.lineage.device` tells the builds apart (`J606L`,
`J606L_car`), but recovery does not look at it.

**The first install (build of 10:53 UTC) restarted for ever**: the LineageOS rings, then a
restart, until the bootloader gave up on slot a (the user: "I see rotating rings that I guess
lineage boot logo", "and then reboot"). Read with a force-debuggable boot image made from the
build's own (`~/aosp/tab/debug-boot/README.txt`; adb answers during the boot) and
`tests/tablet/car/capture.sh`, which saves logcat of each attempt:
`sys.boot.reason.last` was `reboot,zycold-fatal2`, and the system server died at its first
activity start, the car's home screen:

```
java.lang.AbstractMethodError: abstract method "void com.android.server.wm.LaunchParamsController$LaunchParamsModifier.flushLog()"
    on receiver java.lang.Class<com.android.server.wm.CarLaunchParamsModifier>
```

In the source `flushLog()` is a default method of that interface, and the car's class (in
`car-frameworks-service.jar`, `frameworks/opt/car/services`) has none of its own. In this
build's `services.jar` the method was `PUBLIC ABSTRACT` (`dexdump -d`; the notebook's car build:
`PUBLIC`). R8 optimizes `services.jar` on its own and does not see the car's jars, which come
after it on the system server's classpath, so it treated the default body as unused and made
the method abstract (why exactly it judged so was not traced). AOSP switches that optimization off by itself
when jars follow `services` (`build/make/core/android_soong_config_vars.mk`), but LineageOS's
`common.mk` sets `SYSTEM_OPTIMIZE_JAVA ?= true` first. Google's car builds set it to false
(`device/google_car/common/pre_google_car.mk`), and so does `lineage_J606L_car.mk` now (the tablet
product keeps the optimization). The build-output check has a 53rd check for it.

**The build of 11:20 UTC (`ro.build.date` Tue Dec 1 11:19:58 UTC 2026) boots** (slot a written
over the failed one, no second erase: the data had been made by the car build itself):
`sys.boot_completed` 89 s after the restart, current user 10 ("Driver"), display 2000x1200 at
`ROTATION_0`, `GLES: ... Adreno (TM) 610`, the car service, the vehicle HAL and the audio control
HAL found, Google Maps in the home screen's map card, the battery in the top bar, 34 sensors,
SIM loaded, SELinux enforcing, no crash (`tests/tablet/car/test-car-tablet.sh`,
`scripts/tab-check.sh`: all fine but Wi-Fi, which had no network chosen yet; results and the
screenshot in `~/aosp/logs/tab-car-2026-12-01/tablet-1/`). `tab-apps.sh` installed Aurora Store,
YouTube, VLC and Firefox (Google Maps is in the image). The build's own `boot.img` went back on `boot_a` at 11:46 UTC. **Switch USB debugging on with
the build's own boot image, not on the debug one**: at every start Android sets the switch from
`persist.sys.usb.config` (`AdbService.systemReady`), which the debug image supplies itself
(`adb`), so the switch shows on there and a tap stores nothing; with `boot.img` back the tablet
came up with MTP only, no adb interface, until the user switched it on again. **The "Allow USB
debugging" dialog works under the car interface** (adb authorized at 11:56 UTC). On that boot
(`ro.debuggable=0`, enforcing): `test-car-tablet.sh` and `tab-check.sh` without a problem, Wi-Fi
connected (results in `~/aosp/logs/tab-car-2026-12-01/tablet-2/`). **The radio reported voice in
service on UMTS and data in service over IWLAN** (Wi-Fi), with mobile data off (the default):
on the tablet build the network had refused this SIM. No call and no mobile data were tried.
SELinux refusals of that boot, not looked into: `system_app` (thread "AsyncTask #2") calling the
vehicle, audio, audio control and car display services and looking up `suspend_control` and
`tracing.proxy`; `carwatchdogd`, `carpowerpolicyd` and `adbroot` reading a `libutils.so` labelled
`same_process_hal_file`; the shell's own reads of `tab-check.sh`.

**The picture is upright and touch lands where the finger is** (the user, 2026-12-01: "picture is
upright, touch work"): `ORIENTATION_90` for both stays. The pen was not tried (the user has
none).

**The cameras and the motion sensors were a quarter turn off, and are turned with the display
since the build of 12:43 UTC** (`ro.build.date` Tue Dec 1 12:43:13 UTC 2026; a code review of the
car product pointed at both). Their HALs report for the portrait panel: the camera's orientation
as back 90 and front 270 (the user: "Camera works but shows picture 90 degree rotated"), the
accelerometer with gravity on x when the tablet is held upright in landscape, where Android
expects y (measured: (9.4, 0.2, 2.0)). Two patches of Android's own services, each switched on
by a property of the car product with the display's number, 90:

- `patches/frameworks/av/0001`, `debug.camera.orientation_turn=90`: the camera service subtracts
  the turn from a back camera's orientation and adds it to a front camera's (the front camera
  sees the turn from the other side); both become 0. Apps, the old camera API and the transform
  of preview surfaces all read the fixed value.
- `patches/frameworks/native/0001`, `debug.sensors.axes_turn=90`: the sensor service turns the
  HAL's events right after it receives them, before anything uses them: x and y of the
  accelerometer, gyroscope and the rest (bias and limited-axes flags too), the rotation vectors
  composed with the turn, the device orientation's 0-3 shifted. What the service computes itself
  (AOSP's gravity, game rotation vector, limited-axes sensors) follows. Events of a direct
  channel (shared memory between the HAL and an app) are not turned.

Not done through Qualcomm's sensor registry: it is rebuilt on `persist`, next to the factory
calibration, which this project never writes. The tablet has no magnetometer, so no compass.
Checked: a host test of the turning (`tests/tablet/car/axes/axes-test.sh`,
27 checks, including random orientations for which the turned rotation vector must agree with
the turned accelerometer and magnetometer; with one sign of the formula flipped three fail),
`dumpsys media.camera` back 0 and front 0, the accelerometer with the tablet upright in landscape
(0, 9.7, -0.5) (`test-car-posture.sh landscape`), and the user's two photos: saved in landscape,
4160x3120 and 3264x2448, rotation 0.

**The speakers were in the portrait arrangement: both channels sounded from the middle of the
tablet held in landscape.** Fixed in the build of 19:51 UTC (found by the same code review;
measured with the user listening). The four Awinic amplifiers' channel arrangement
(`aw882xx_spin_switch`) is set by the tablet's amplifier library from the rotation that
Android's audio service sends to the audio HAL (`ro.audio.monitorRotation` in Lenovo's
`vendor.prop`): `speaker_spin_<rotation>` in the mixer paths, and `speaker_spin_90` is `spin_270`.
Two faults:

- The car's display stays at rotation 0, so the audio service sent "rotation=0", the portrait
  value. `patches/frameworks/base/0007` adds `debug.audio.rotation_turn` (90 in the car product)
  to the rotation the HAL gets; Qualcomm's HAL then also takes stereo recording as landscape.
- **The driver hands the arrangement to the speakers' module in the audio DSP, which takes it only
  while the speakers play and starts every playback at `spin_0`.** A rotation sent while nothing
  plays (at boot, and the car's display never turns) is lost: the kernel logs `aw_dsp_write_spin:
  write spin failed`. Reading the switch while nothing plays fails as well and reports `spin_0`, so
  such a reading says nothing. The amplifier library (`device/arm64_tablet/J606L/amplifier`) now sends
  the arrangement of the last rotation again when the speakers start (`output_stream_start`, the
  first stream on them), and for the tablet product too: there every playback started in the
  portrait arrangement until the tablet was turned while it played. Not yet built or heard on the
  tablet product.

Measured on the car build with `StereoTone` (`~/aosp/logs/tab-car-2026-12-01/speakers/`: a low
tone in the left channel only, then a high one in the right only), `tinymix aw882xx_spin_switch`
read during the playback (root): before the fix `spin_0`, and the user heard both tones "from
the middle"; with `spin_270` written by hand during a playback, and on the fixed build with
nothing written, the low tone on the left and the high one on the right. `test-car-speakers.sh`
plays silence twice, with the DSP stopped in between, and wants `spin_270` both times.

**After a restart the screen stayed at "Android is starting…" until something was touched**
(found by the user on 2026-12-02). The Driver user's start is finished only when a screen
reports idle after the switch to it; here the system UI answers the switch about 2 s late, so
the Driver's "Android is starting…" screen was already open and idle before it, and nothing
reported again until a tap or the USB debugging dialog opened another screen.
`patches/frameworks/base/0008` (switched on by `debug.wm.user_switch_idle_now=1` in this
product only) runs that idle at once in this case. Fixed in the builds of 18:57 and 19:33 UTC
on 2026-12-02: on the tablet the Driver started 0.6-0.8 s after the switch and the launcher came
up by itself (`tests/tablet/car/test-user-switch.py`; `docs/notes/tablet-car.md` has the times).

**"Always allow from this computer" lay over the key's fingerprint in "Allow USB debugging?"**
(2026-12-02): AOSP's landscape car dialog puts its message and its custom view at the same place.
This product's framework overlay (`rro_overlays/FrameworksOverlay`) places the view below the
message (since the build of 20:40 UTC in a vertical column where a long message scrolls); in the
build of 20:02 UTC, checked on the tablet by the resource lookup
(`tests/tablet/car/test-car-dialog.sh`) and seen right by the user; the build of 20:40 UTC not yet
looked at.

Not known yet: the boot animation (drawn for the portrait panel), Bluetooth in the car
roles, a call and mobile data, and what the screen does when the tablet is turned (the car
interface does not rotate).

## The way back to Lenovo's firmware

The same fastboot restore as on 2026-11-28 (lenovo-tab project), from
`~/aosp/tab/S320435/images/` (check `sha256sum -c SHA256SUMS` there first). Battery at
50 % or more.

1. Into the bootloader (`adb reboot bootloader`, or Volume Down + Power); `fastboot getvar
   unlocked` says yes.
2. `fastboot flash boot_a boot.img`, `dtbo_a dtbo.img`, `vbmeta_a vbmeta.img`,
   `vbmeta_system_a vbmeta_system.img`, `recovery_a recovery.img`; `fastboot set_active a`.
3. `fastboot reboot fastboot`; in fastbootd `system_a super_2.img`, `system_ext_a
   super_3.img`, `product_a super_4.img`, `vendor_a super_5.img`.
4. `fastboot -w` (Lenovo's Android cannot read LineageOS's data), `fastboot reboot`.

That gives S320435 without root; the Magisk root of 2026-11-28 is redone as the lenovo-tab
notes say. **Never `fastboot flashing lock`** unless every partition is stock and verified:
otherwise the tablet does not start and needs EDL. For EDL, S320391's service package is the
newest with plain flash XMLs (lenovo-tab notes).

## Measured

- 2026-11-29: the first Soong analysis of `lineage_J606L` was killed by the kernel at 55 GB
  resident (62 GB machine, 512 MB swap). `build-aosp.sh` now gives `soong_build` a soft
  memory limit for this device (`SOONG_BUILD_GOMEMLIMIT`, `patches/build/soong/0001`).
  With 46 GiB the analysis took 3 minutes and peaked at 48.1 GB.
- The first full build stopped after 5 hours at the kernel: Lenovo's USB-C driver had a
  definition without a prototype, which every clang of the tree rejects under the kernel's
  `-Werror=strict-prototypes` (the driver was written for clang 12).
  `patches/kernel/lenovo/sm6115/0001` adds the `(void)`; a `make -k` of the whole kernel and
  its modules found no other error. Kernel 4.19.325, clang 22.0.2, `Image.gz` 18 MB, 32 modules.
- `build-manifest.xml` needs every project of the manifest in the tree: the tree lacked
  `hardware/qcom-caf/sm8850/audio/mcs` (tracked since 2026-11-20, never fetched), now fetched
  with `scripts/sync-projects.sh`. `repo list -a` shows unsynced projects; plain `repo list`
  hides them.
- A build after those: 33 minutes. `system` + `system_ext` + `product` + `vendor` =
  4,070,686,720 of the 6,438,256,640 bytes of one slot's group in `super`. `boot.img` header 2,
  LZ4 ramdisk (the kernel has `CONFIG_RD_LZ4`), the stock dtb and dtbo byte for byte,
  `vbmeta` flags 3. The build uses Virtual A/B (as the J606F tree that booted on this board);
  the tablet's own `super` has none, which matters for updates (M4), not for this install.
- The notebook's build is unchanged by all of it (3,737 of 3,744 files identical, the 7
  `build.prop` files differ only by the build time), once `install_project_device` keeps the
  tablet's folders out of other devices' builds: `device/arm64_tablet/J606L` is taken out of the
  tree and `vendor/lenovo/J606L` gets a `.find-ignore` (`OWN_DEVICE_ONLY` in `scripts/env.sh`).
  Without that, Soong stopped for the notebook at the amplifier's `audio.primary.bengal`.

## The first install (2026-11-29 and the night after)

`tab-flash.sh --yes` wrote the bootloader part and stopped at fastbootd: fastboot 37 lists a
device there as `SERIAL fastbootd`, and the script looked for `fastboot` only (fixed, with a
test). The six fastbootd commands (`system_a`, `system_ext_a`, `product_a`, `vendor_a`, `-w`,
`reboot`) were then run by hand, exactly as the script prints them. A complete run of the
fixed script on the tablet has not happened since.

The first boot stopped behind Lenovo's red logo. What it took to see why:

- **`fastboot boot IMAGE` is no test on this bootloader**: it starts the image in charger mode
  (`androidboot.mode=charger`: a battery logo, no USB). Two diagnosis boots made that way said
  nothing. Write the image to `boot_a` or `recovery_a` instead.
- **The kernel's last log survives a forced restart** (Power + Volume Down until the
  bootloader): the DTBs carry a `ramoops@66400000` region (added by `stock-dtb.py`), and a
  recovery with root (below) reads `/sys/fs/pstore/console-ramoops-0`.
- **The build gives no adb before the setup screen**: LineageOS's `common.mk` makes a
  userdebug build `ro.debuggable=0` and `ro.adb.secure=1`. A force-debuggable boot image
  (the build's ramdisk plus `adb_debug.prop`, `force_debuggable` and the userdebug policy
  from `ramdisk-debug.img`; init loads them because the unlocked bootloader says `orange`)
  gives adb and logcat from the first seconds. The images and the recipe are in
  `~/aosp/tab/debug-boot/` (`README.txt` there).
- **When slot a has used up its tries, the tablet stays in the bootloader** (no switch to
  slot b, whose system is empty). `fastboot set_active a` gives it new tries.

The faults, in the order they appeared:

| Fault | Fix |
|---|---|
| The display service never came up: Lenovo's `libsdmextension.so` (S320435) lacks the panel-feature entry point that this tree's display code asks for, and the code then refuses the display | `patches/hardware/qcom-caf/sm8250/display/0001`: the display is created without panel features |
| Then the display service crashed at every first frame: Lenovo's library divides by its own size of a layer (3,304 bytes), this tree's is 6,104 | `libsdmextension.so` left out of the image (`proprietary-files.txt`): the display code's built-in resource manager runs instead |
| Every frame refused by the kernel (`r1 only virt plane:69 not supported`): that resource manager reserved the only real DMA pipe for the boot splash and handed out a virtual one | `0002`: reserve splash pipes only when there are two, never hand out a virtual pipe |
| A blue screen after the power button turned the screen off and on: the resource manager votes zero bandwidth, and any vote switches the kernel's own vote off | `0003`: send no votes when all are zero; the kernel then votes its maximum (more power with the screen on) |
| The power service failed at every start (`libperfmgr.so` not found) | its Soong namespace in `PRODUCT_SOONG_NAMESPACES` (`device.mk`) |
| Under enforcing SELinux: one wakeup source without its label; the GPU firmware and the Wi-Fi MAC address read by processes that may not | `genfs_contexts` line for `spi1.0/wakeup`; the two refused reads are silenced, because the kernel then asks ueventd for the file (`CONFIG_FW_LOADER_USER_HELPER_FALLBACK=y`), which may read it (`kernel.te`, `surfaceflinger.te`) |
| Some boots had no sound at all while every player ran (boots 4, 6, 11 and 12 of the install; a cold boot "fixed" it): audioserver came up more than 5 s after the framework's AudioService started (`StartAudioService took` 5,049-5,465 ms in those boots, 3,948-4,954 ms in good ones). AudioService then keeps an empty list of audio strategies for the whole boot (`Failed to init min/max for volume group -1` every 2 s), no volume range reaches the audio policy, and every track plays at volume nan (`dumpsys media.audio_flinger`: `G db` and `PortVol dB` say `nan`) | `audio.service.client_wait_ms=20000` in `PRODUCT_PRODUCT_PROPERTIES` (`device.mk`): the framework waits up to 20 s for audioserver (stock 5 s; before Android 16 it waited without a limit). Shown on the tablet by restarting the framework with audioserver held back 8 s (`tests/tablet/sound/fwrestart.sh` and `fwmeasure.sh`): with 5 s, 92 failures, `nan`, test pulses not heard by the microphone (-130 to -144 dBFS); with 20 s, set by hand and then from the installed build, no failure, -37 dB, pulses at -95 dBFS |
| Mobile network "out of service" whatever the modem said: Android 17 asks a WLAN network service at every service-state poll, and Qualcomm's `vendor.qti.iwlan` (named by the overlay) never answers. Lenovo's radio runs in legacy IWLAN mode (`ro.telephony.iwlan_operation_mode=legacy`), which Android 17 no longer has | the overlay names no WLAN data, network or qualified-networks service (`rro_overlays/FrameworksOverlay/res/values/config_telephony.xml`) |
| Xvid films (MPEG-4 Part 2 with B-frames) played slowly and jerkily in VLC (1,740 "picture is too late" lines in two minutes, the processor 87 % idle), and nothing on the tablet decoded AC-3: Android's own MPEG-4 decoder (`c2.android.mpeg4.decoder`) decodes the first picture of a packed packet and drops the B-frame ("decoded frame, ignoring further trailing bytes"), Qualcomm's hardware has no MPEG-4 Part 2, and Android no AC-3 | LineageOS's FFmpeg codec service, with Android switched to AIDL Codec2 (section "Video and sound formats") |

`J606L_SELINUX_PERMISSIVE=true` (off by default) builds a permissive boot image for a
bring-up; until 2026-11-30 `container.sh` did not pass it into the container, so it did
nothing. Every image on the tablet is built without it.

## State of the tablet (2026-11-30, last change 14:37 UTC)

Slot a: `system`, `system_ext`, `product`, `vendor`, `vbmeta_system` of the build of
00:07 UTC on 2026-11-30 (`ro.build.date` Mon Nov 30 00:09:18 UTC 2026), and since 06:15 UTC
that day the build's own `boot.img` and `recovery.img` on `boot_a` and `recovery_a` (kernel and
device tree identical to the debug image's); `dtbo_a` and `vbmeta_a` from the install. Slot b
untouched. SELinux enforcing with the build's precompiled policy (init logged no `Compiling
SELinux policy`), `ro.debuggable=0`, `ro.adb.secure=1`; adb after the user switched on USB
debugging and allowed this PC. `tab-check.sh`: 0 problems; the only refusals of the boot are
its own reads (`proc_asound`, `vendor_sysfs_battery_supply`). The debug images stay in
`~/aosp/tab/debug-boot/` for a boot that does not reach the screen.

**Since 11:37 UTC on 2026-11-30** (boot 16): `system`, `system_ext`, `product` and
`vbmeta_system` of the build of 11:24 UTC (the audio wait above); `vendor` of the build of
10:45 UTC (the amplifier's speaker feedback, off unless `debug.j606l.aw_feedback=1`); on
`boot_a` the force-debuggable `boot-adb-enforcing.img` (enforcing; root through Developer
options → Rooted debugging and `adb root`), for the sound tests. The build's own `boot.img`
goes back on before the tablet is handed over.

**Since 12:30 UTC on 2026-11-30** (boot 17): `system`, `system_ext`, `product` and
`vbmeta_system` of the build of 12:22 UTC (microG in the image); `vendor` still that of
10:45 UTC (its files equal the new build's except the `build.prop` dates and the build ID of
the amplifier library, whose code bytes are the same); `boot_a` still the debug image.
`microgcheck.sh`: both microG apps in `/product/app`, location `GRANTED_BY_DEFAULT`, exempt
from battery saving, network and fused location provider, Google's certificate reported to
other apps; `tab-check.sh` 0 problems; no "Failed to init min/max" line (the audio wait
holds). At 12:32 UTC `tab-apps.sh` installed the five apps (53 s over USB); each started
once from the PC with no crash and no hang (Maps and YouTube with their permission
questions on top).

**Since 12:38 UTC on 2026-11-30** (boot 18, the user's "Restart is ok, put the boot image back"):
the build's own `boot.img` of 12:22 UTC on `boot_a` again (`9328a8e7`); `ro.debuggable=0`, adb
as the shell user only (USB debugging stayed allowed for this PC), SELinux enforcing.
`microgcheck.sh` 0 problems: **Google's certificate is still reported for microG without the
debug image**, as `MicrogUtils`'s compiled-in check predicted; `tab-check.sh` 0 problems (the
sound card and the kernel's battery capacity unreadable to the shell, as with every own boot
image); the five apps still installed.

**Since 14:37 UTC on 2026-11-30** (the FFmpeg codec service, section "Video and sound formats"):
all nine slot-a images (`boot`, `dtbo`, `vbmeta`, `vbmeta_system`, `recovery`, `system`,
`system_ext`, `product`, `vendor`) of the build of 14:21 UTC (`ro.build.date` Mon Nov 30
14:06:11 UTC 2026), written through fastbootd (`flash-slot-a.sh`; `boot.img` and `dtbo.img`
unchanged from before): for the first time slot a holds one build. SELinux enforcing,
`ro.debuggable=0`; `tab-check.sh` 0 problems, `microgcheck.sh` 0 problems, the five apps still
installed, the user's two films in Download.

| Hardware | State |
|---|---|
| Screen | Works: 1200x2000, drawn by the GPU (Adreno 610), on 22 s after the kernel started. The user turned it off and on with the power button: no blue screen (2026-11-30, "Everything work good") |
| Touch, pen | The user worked Settings with the touch screen (2026-11-30); Android sees 2 touch screen devices and 1 stylus device. The pen not tried |
| Wi-Fi | Works: connected to the user's network, ping answered; the factory MAC address from `persist` |
| Bluetooth | On; nothing paired |
| Sound | Heard by the user (2026-11-30); the audio service opens 5 output threads. The boot race that left some boots silent is fixed (faults above). The amplifiers' speaker feedback ran with sound in boots 14 and 15 and stays off by default. **Found on the car build on 2026-12-01: every playback started in the portrait speaker arrangement** until the tablet was turned while sound played (the car section has how it was measured); the amplifier library resends it at every start since then, not yet built for this product |
| Cameras | 2; the user saw the camera's picture (2026-11-30) |
| Sensors | 34 (accelerometer and gyroscope BMI220, light LTR578, proximity TMF8801, and the derived ones) |
| Location | Works: Google Maps showed the user's position (2026-11-30, "Maps shows my position now"). Qualcomm's GNSS in the modem (`GNSS Hardware Model Name: qcom;MPSS.HA.1.0...KAMORTA`); first fix 63 s after Maps asked (the first ever on this tablet; two earlier requests of 19 and 68 s ended without one), then 48 fixes in a row, mean accuracy 29 m, with GPS, GLONASS and BeiDou (`dumpsys location`, `GNSS_KPI`). microG gives no network position (no online service) |
| Battery | Android reports the level and the voltage (100 %, 4,203 mV on USB power) through the device's own health service |
| Mobile network | The SIM is read (loaded). The mobile network still gives emergency calls only: on 2026-11-30 voice "searching" on UMTS, the night before LTE `REG_DENIED` with cause 15 ("no suitable cells in tracking area"), GSM and UMTS "emergency calls only"; most cells it sees belong to the SIM's own operator. The tablet sends the usual attach settings without error. Data registration shows IWLAN while Wi-Fi is on: the modem's own registration over Wi-Fi in legacy mode, which is not mobile data. Mobile data is switched off in Settings. The user thinks the SIM has mobile data; whether LTE worked on Lenovo's firmware is not known |
| Without the SIM | The user booted the tablet once without the SIM (2026-11-30, "Done"); its logs were not read (the SIM was back before the PC looked), so whether anything crashed then is not known |
| Calls, SMS | Not tried |
| Video and sound formats | Qualcomm's hardware decodes H.264, HEVC and VP9; LineageOS's FFmpeg codec service decodes Xvid/DivX (MPEG-4 Part 2 with B-frames), MPEG-2, AC-3, ALAC and MP2 on the processor since 14:37 UTC on 2026-11-30; Android's own decoders do the rest (section "Video and sound formats"). The user: VLC and Gallery play the Xvid films with sound, YouTube plays (2026-11-30) |
| Apps | microG in the image (2026-11-30, checks above); Aurora Store, Google Maps, YouTube, VLC and Firefox installed by `tab-apps.sh`, each started once from the PC. Maps shows the user's position (GPS, row above). YouTube works (the user: "now looks good") **after the user switched on Google device registration and Google SafetyNet in microG Settings** (both off by default in microG): without them YouTube's first screen waits for ever behind a spinner, because YouTube asks microG for a proof-of-origin token, which Google issues only after DroidGuard's device check (microG's log: `DroidGuard should not be available locally`, `Checkin disabled`, and `buildPoToken -> response token data is missing or empty` every 2 s). With them: checked in at 15:13 UTC+2, tokens from 15:14 on (`responseStatusToken result: 720`); the tablet passes the check with its unlocked bootloader and userdebug build. The settings live in the user's data: a factory reset turns them off again. Firefox opened a page and Aurora Store found an app in a search (the user: "done" for each). VLC plays the user's Xvid films smoothly since the FFmpeg codec service (section "Video and sound formats") |
| Updates over adb (slot b) | Not done |
