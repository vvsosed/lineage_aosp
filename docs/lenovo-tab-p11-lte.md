# LineageOS 24.0 on the Lenovo Tab P11 LTE (TB-J606L)

`lineage_J606L`: LineageOS 24.0 (Android 17), userdebug, for the Lenovo Tab P11 LTE, with
the vendor files of Lenovo's last firmware, S320435 (Android 11, March 2025). The device
folder is `device/lenovo/J606L/` of this project, built on LineageOS's Fxtec Pro1-X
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
  `device/local/apps/google`. `install_project_apps` puts them into the tree for every build
  **when all three of microG's two files and the Google Maps file are in `~/aosp/apps`**
  (the notebook's car image needs Maps); with one missing the tablet's build stops with an
  error (`device/lenovo/J606L/microg.mk`), because an image without microG would leave the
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
their first start. Tests (outside git): `~/aosp/logs/tab-apps-2026-11-30/tests/`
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
- Measured on the tablet (tests outside git in `~/aosp/logs/tab-ffmpeg-2026-11-30/tests/`, results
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
  tablet's folders out of other devices' builds: `device/lenovo/J606L` is taken out of the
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
| Some boots had no sound at all while every player ran (boots 4, 6, 11 and 12 of the install; a cold boot "fixed" it): audioserver came up more than 5 s after the framework's AudioService started (`StartAudioService took` 5,049-5,465 ms in those boots, 3,948-4,954 ms in good ones). AudioService then keeps an empty list of audio strategies for the whole boot (`Failed to init min/max for volume group -1` every 2 s), no volume range reaches the audio policy, and every track plays at volume nan (`dumpsys media.audio_flinger`: `G db` and `PortVol dB` say `nan`) | `audio.service.client_wait_ms=20000` in `PRODUCT_PRODUCT_PROPERTIES` (`device.mk`): the framework waits up to 20 s for audioserver (stock 5 s; before Android 16 it waited without a limit). Shown on the tablet by restarting the framework with audioserver held back 8 s (`~/aosp/logs/tab-feedback-2026-11-30/tools/fwrestart.sh` and `fwmeasure.sh`): with 5 s, 92 failures, `nan`, test pulses not heard by the microphone (-130 to -144 dBFS); with 20 s, set by hand and then from the installed build, no failure, -37 dB, pulses at -95 dBFS |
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
| Sound | Heard by the user (2026-11-30); the audio service opens 5 output threads. The boot race that left some boots silent is fixed (faults above). The amplifiers' speaker feedback ran with sound in boots 14 and 15 and stays off by default |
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
