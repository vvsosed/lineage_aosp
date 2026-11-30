# Lenovo Tab P11 LTE (TB-J606L): LineageOS 24 (Android 17) from this project's tree

Design, 2026-11-29. Status: the user approved the outline in chat ("approved, lets go");
this document writes it down for the plan.

## Intent

The user's Lenovo Tab P11 LTE runs Lenovo's Android 11 (S320435, rooted with Magisk). They
asked: "I have connected Lenovo Tab. Can we prepare AOSP for this tab as we did for xiaomi
notepad?" Of three routes (a port into this project's Android 17 tree, the J606F author's
Android 16 tree as it is, a ready-made GSI) they chose the first, **route A**, and for the
tablet's role **"Normal tablet first"**: LineageOS's own tablet interface, with a car layer
possibly later as a second product (the way `tm1709_car` sits on `tm1709`).

Why this route: one source tree for the notebook and the tablet, and the platform for this
chip is maintained by LineageOS itself (the Fxtec Pro1-X, same SoC, is an official
lineage-24.0 device).

## Goals, in order (each is a milestone; the next starts when the last one is met)

1. **M1, boot:** `lineage_J606L` (userdebug) reaches the home screen. Display (1200x2000),
   touch, pen, Wi-Fi, sound out, charging and a real battery level, USB with adb, both
   cameras taking a photo.
2. **M2, LTE data** with the user's SIM card.
3. **M3, calls and SMS** (IMS / VoLTE): only if the user wants them; ask when M2 is met.
4. **M4, updates over adb** from the PC with `update_engine`, as `scripts/notebook-update.py`
   does for the notebook.

## Non-goals

- An Android Automotive variant (later, as its own product, if the user asks).
- Google apps or microG.
- An official LineageOS device, user builds, release keys.
- A newer kernel than 4.19.

## Anti-goals (failures even if everything builds)

- **The notebook's build changes.** Adding the tablet must leave `aosp_tm1709_car` building
  and producing the same partitions. Everything this work puts into the shared tree (device
  folder, vendor folder, kernel project, patches) must be inert for the notebook's products.
- **A tablet that fastboot cannot restore.** This work writes only `boot`, `dtbo`, `vbmeta`,
  `vbmeta_system`, `recovery` and the logical partitions in `super` (`system`, `system_ext`,
  `product`, `vendor`) of the slot it installs, and formats `userdata`/`metadata`. The
  firmware partitions `modem`, `dsp`, `bluetooth` only with S320435's own stock images
  (`NON-HLOS.bin`, `dspso.bin`, `BTFM.bin`, as the stock restore of 2026-11-28 did for slot
  a) and only at the user's word. Never the boot chain (`xbl`, `abl`, `tz`, ...), never
  `fastboot flashing lock`. `persist`, `modemst1`, `modemst2`, `fsg` and `fsc` are never
  flashed, formatted or erased by this work; Android using them at run time, as stock does,
  is expected.
- **No way back to stock.** The fastboot restore of S320435 (done on 2026-11-28 in the
  `lenovo-tab` project) must stay possible.
- **Lenovo's files or the tablet's identifiers published.** The proprietary files never go
  into this git repository; the serial number, Bluetooth MAC and PSN (in
  `lenovo-tab/device-info/getprop.txt`) never go into it either.

## Facts this rests on (checked 2026-11-28/29)

The tablet (its adb serial is in the lenovo-tab project's notes and is the same number as
`ro.serialno`, so it never appears in this repository: scripts take it from `TAB_SERIAL` or
find the one device whose product is the J606L; dumps in
`/home/vvsosed/Documents/repo2/lenovo-tab/device-info/`):

- SM6115 (`bengal`), `soc_id` 444 (the chip with a modem; the Wi-Fi model J606F has 445,
  "bengalp"). 4 GB RAM, 1200x2000 at density 240.
- Launched with Android 10 (`ro.product.first_api_level` 29); the vendor's manifest says
  `target-level="4"`, VNDK 30. Kernel 4.19.157, boot image header v2.
- A/B (`ro.build.ab_update`), no Virtual A/B. Partitions include `boot_a/_b`, `dtbo_a/_b`,
  `recovery_a/_b`, `vbmeta_a/_b`, `vbmeta_system_a/_b`, `super` (12 GiB, group
  `qti_dynamic_partitions` of 6438256640 bytes per slot), `metadata`, `userdata`.
  File-based encryption.
- Bootloader unlocked (state orange). Stock firmware zip:
  `/home/vvsosed/Documents/repo2/lenovo-tab/firmware/TB-J606L_S320435_250303_ROW.zip`
  (`super_2` system, `super_3` system_ext, `super_4` product, `super_5` vendor, plus boot,
  dtbo, recovery, firmware images). It is untrusted data: unpack it into a directory of its
  own and run any Python on it with `-I`. `unzip` is missing on the PC; `7z` works.
- The tablet project's own rules (`/home/vvsosed/Documents/repo2/lenovo-tab/CLAUDE.md`)
  apply: never reboot, flash or unlock unless the user asks in that message, check the
  battery first, address the tablet by its serial, a USB port on the motherboard.
- Slot b still holds S320421's boot chain and firmware (`modem_b`, `dsp_b`, `bluetooth_b`)
  and empty logical partitions; slot a has S320435's. The build's Lenovo files are
  S320435's, so the build runs on slot a; an update over adb (M4) writes slot b.

Android 17 and this tree (`/media/SosedData2/aosp/lineage-24.0`):

- The framework compatibility matrices are levels 7, 8, 202404, 202504, 202604, 202704, so
  the stock vendor (level 4) cannot be used as it is. Like the J606F tree, the vendor
  partition is built from source plus Lenovo's blobs, with a device manifest of a level the
  framework accepts.
- The network BPF loader needs kernel 5.10 for Android 17; LineageOS's
  `ro.bpf.kver_override` lets an older kernel through. The Pro1-X sets
  `ro.bpf.kver_override=5.10.239` and runs LineageOS's 4.19.325 kernel.
- Qualcomm's hardware layer is set up only for `lineage_*` products (`LINEAGE_BUILD` →
  `BoardConfigLineage.mk` → `hardware/qcom-caf/common/BoardConfigQcom.mk`). `bengal` is in
  `UM_4_19_FAMILY`, whose `QCOM_HARDWARE_VARIANT` is `sm8250`; `hardware/qcom-caf/sm8250`,
  `device/qcom/sepolicy_vndr`, `device/qcom/sepolicy-legacy-um` and
  `vendor/qcom/opensource/*` are in the tree already. The kernel is not.
- Android 17's `RIL.java` still talks to the HIDL radio service 1.4, and
  `hardware/qcom-caf/common/vendor_framework_compatibility_matrix.xml` accepts radio 1.0-1.4.
  The J606L vendor has `@1.4::IRadio/slot1`, ISap 1.2, radio config 1.1, QTI's IMS services
  and the modem daemons (`qcrild`, `netmgrd`, `ims*`, `cnd`, `ipacm`, `pd-mapper`,
  `rmt_storage`, `tftp_server`, `port-bridge`).
- The stock `dtbo` has 17 overlays. "Lenovo P11 LTE PVT" (msm-id 417 and 444, board-id
  34/3) is byte-for-byte the "Lenovo P11 WIFI PVT" overlay except its model, `compatible`
  (`qcom,bengal-idp`, `qcom,bengal`, `qcom,idp` against `bengalp`) and msm-id. The modem is
  described in the chip-level device tree, not the overlay.
- The build's scripts already handle a LineageOS product: `PRODUCT_PREFIX=lineage` makes
  `scripts/build-aosp.sh` run `breakfast $AOSP_DEVICE`; `install_project_device` copies
  every `device/*/*` folder of this repository that has an `AndroidProducts.mk`. Roomservice
  does not handle device trees that no repo manifest lists, so every dependency has to be in
  the tree beforehand.

The sources to build from:

- **Fxtec Pro1-X**, `LineageOS/android_device_fxtec_pro1x`, branch lineage-24.0: the base
  (board settings, init, sepolicy, Qualcomm HAL selection, telephony and IMS packaging).
  Kernel `kernel/fxtec/sm6115` (4.19.325), `TARGET_KERNEL_CONFIG := vendor/bengal-perf_defconfig
  vendor/ext_config/pro1x.config`, header v2, separate dtbo, recovery partition,
  `BOARD_USES_LEGACY_IMS_SEPOLICY`.
- **J606F tree**, `pablocpas/android_device_lenovo_J606F`, branch lineage-23.2 (Android 16,
  Wi-Fi model, on Lenovo's S320383): the Lenovo parts (panel, touch and pen, sound
  amplifier, init and configuration files, overlays), its list of proprietary files (832
  entries, no radio or IMS), and 14 patches to Android, mostly for the stock kernel. Its
  README: with the stock kernel display, touch and pen, Wi-Fi, sound, both cameras,
  charging and Widevine L1 work; the 4.19.325 kernel was only booted from RAM, and its
  Lenovo charging logic is not validated.
- **Kernel**, `pablocpas/android_kernel_lenovo_sm6115`, branch `j606f-4.19.325`: LineageOS's
  `kernel_fxtec_sm6115` 4.19.325 plus Lenovo's drivers, `lenovo/*.dtsi`, `j606f-overlay.dts`
  (model "Lenovo P11 WIFI PVT", msm-id 445 and 420, board-id 34/3) and
  `vendor/ext_config/j606f.config`. It has no J606L board file.

## How it is built (decided in the outline)

- **Product** `lineage_J606L`, device folder `device/lenovo/J606L/` in this repository,
  copied into the tree by `install_project_device` like the notebook's. Built in the same
  container and tree: `AOSP_DEVICE=J606L PRODUCT_PREFIX=lineage`.
- **Base** Pro1-X, plus the J606F tree's Lenovo parts.
- **Kernel** `pablocpas/android_kernel_lenovo_sm6115` at a pinned commit of `j606f-4.19.325`
  in `manifests/lineage_aosp.xml` (path `kernel/lenovo/sm6115`), built inline by LineageOS's
  kernel build, plus a J606L board overlay (the Wi-Fi overlay with model, `compatible` and
  msm-id changed) as a patch under `patches/kernel/lenovo/sm6115/`.
- **Proprietary files** extracted from the S320435 zip, radio and IMS included, into
  `vendor/lenovo/J606L/` in the source tree only, not into git.
- **Testing** happens on the tablet itself: this project's VMs are x86_64, the tablet arm64,
  so the notebook's rule "try every build in a VM first" cannot apply here. The safety net
  is the stock restore by fastboot.
- **Flashing** only at the user's word in that message, battery checked first, within the
  partition list of the anti-goals.

## My calls (the user has not decided these; change them if they are wrong)

- **Shipping API level 29**, matching the tablet (the Pro1-X says 30).
- **The first install goes to slot a, the way the stock restore of 2026-11-28 went**: in the
  bootloader's fastboot `boot_a`, `dtbo_a`, `vbmeta_a` (verification off), `vbmeta_system_a`,
  `recovery_a`, `fastboot set_active a`; in fastbootd `system_a`, `system_ext_a`,
  `product_a`, `vendor_a`; `fastboot -w`. Not a sideload: that writes the inactive slot b,
  whose firmware is S320421's. The format removes whatever is on the tablet. **Ask the user
  about the tablet's data at that point** (a file backup of 2026-11-24 exists in
  `/media/SosedData2/Documents/Lenovo Backup/`).
- **No stock-kernel path.** The stock 4.19.157 kernel would need the J606F tree's BPF and
  other kernel workarounds ported to Android 17; if 4.19.325 fails in a way that needs a
  comparison, that is brought back to the user.
- **Charging only while watched** until the 4.19.325 kernel's Lenovo charging code has been
  seen to work (temperature, voltage, current read every minute; the test ends above 45 °C
  or when the charger keeps pushing at full charge); the user is told not to leave it
  charging alone before that.
- **Configuration files may live in the device folder** (mixer paths, audio platform info,
  init scripts, idc/kl files), as LineageOS device trees and the J606F tree keep them;
  binaries, firmware and the stock device tree blobs come only through extraction.
- **No second system kept.** After the install there is no stock slot to boot back into; the
  way back is the full fastboot restore of S320435 plus a data format.
- **Patches to Android start at zero.** One is added under `patches/<project>/` only when a
  build or a boot shows that it is needed, with the reason in its text, like the notebook's.
  The J606F tree's 14 patches are the reference for what may come up; most of them exist for
  Lenovo's 4.19.157 kernel. A patch must not change the notebook's build (see anti-goals);
  where it could, it is switched by a board or product setting that only the tablet sets.
- **Only the new projects are fetched**, with a sync of those projects alone; never a full
  `repo sync` for this (it would move the notebook's tree).
- **SELinux enforcing** is the target from M1 on. A permissive build is allowed while bringing
  the device up, as a separate switch that is off by default, never as what goes onto the
  tablet as the final state.
- **No commits** unless the user asks (project rule); the plan's steps say what to stage.
- Updates (M4) reuse `scripts/notebook-update.py` if it works with a USB serial instead of
  an address, otherwise a tablet variant of it.

## The user's answers of 2026-11-29

- **Backup before the first install: yes.** Done the same day: read-only copies of `persist`,
  `modemst1`, `modemst2`, `fsg` and `fsc` (each equal to the tablet's own `sha256sum` of the
  partition) in `/media/SosedData2/Documents/Lenovo Backup/partitions-2026-11-29/`, with
  `SHA256SUMS` and a README. They hold the IMEI: never into git.
- **Slot b's firmware for M4: yes**, S320435's own `NON-HLOS.bin`, `dspso.bin` and `BTFM.bin`
  to `modem_b`, `dsp_b` and `bluetooth_b`, when M4 is reached, battery checked first.

## Constraints

- `BUILD_JOBS=8`. Switching the build to another product repeats the Soong analysis (about
  46 GB of RAM at its peak): no VM runs during it, and `free -g` is checked first. The first
  arm64 build compiles everything again for arm64 (the first x86_64 build took 3 h 20 min).
  The NVMe has 223 GB free after the clean-up of 2026-11-29.
- Downloads at 4-5 MiB/s; GitHub's API allows 60 requests an hour, so read files through
  `raw.githubusercontent.com` or `codeload.github.com`.
- Never edit a container-side script while its container runs.
- The notebook's own rules (an update needs the user's word, and so on) are untouched by this
  work; the notebook is not part of it.

## Verification

Before anything is flashed, on the PC:

- The build produces `boot.img`, `dtbo.img`, `vbmeta.img`, `vbmeta_system.img`,
  `recovery.img` and the update package, and the build's own VINTF check passes.
- `boot.img`: header v2, the kernel command line of the board, a dtb with msm-id 444.
  `dtbo.img`: the J606L overlay (msm-id 444, board-id 34/3). The `lenovo-tab` project's
  `tools/bootimg_info.py`, `tools/avb_check.py` and `tools/lp_info.py` read these.
- The logical partitions fit one slot's group (6438256640 bytes) of the 12 GiB `super`.
- The notebook's build is unchanged: after the tablet's pieces are in the tree,
  `aosp_tm1709_car` builds and its partitions' file lists and hashes equal those of the
  build before (the plan picks the exact comparison).

On the tablet, per milestone, over adb: boot completes; SurfaceFlinger uses the Adreno GPU;
the touch and pen input devices exist and report; Wi-Fi connects; sound plays; `dumpsys
battery` matches the kernel's battery; the camera service lists both cameras and a photo
is taken (by the user or with their OK); no crash loop, no SELinux denial that breaks a
function. M2: the SIM registers and data flows over the mobile network. M4: an update
installs and the next boot comes from the other slot.

## Left to the builder

The exact files taken from each tree, how `extract-files` is run on the unpacked images,
whether the dtbo is built from the kernel or taken from stock, the make targets, how IMS is
packaged, and every fix that the build and the boots ask for.

## Risks

- The 4.19.325 kernel was only booted from RAM, on the Wi-Fi model; its charging logic is not
  validated.
- LTE has not been shown on Android 16 or 17 for this device by anyone.
- QTI's IMS pieces on `system_ext` come from an Android 11 build and may not run on
  Android 17: then M3 needs other ones (the Pro1-X's are a candidate).
- The first build's time and disk use, and the RAM peak of the product switch.
