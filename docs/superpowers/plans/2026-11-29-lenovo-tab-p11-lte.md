# Lenovo Tab P11 LTE (TB-J606L) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build `lineage_J606L` (LineageOS 24, Android 17, userdebug) for the Lenovo Tab P11 LTE in this project's tree, install it, and bring up M1 (boot and hardware), then M2 (LTE data), M3 if wanted, M4 (updates over adb).

**Architecture:** A device folder `device/lenovo/J606L/` in this repository, made by a three-way merge: Lenovo's changes in the J606F tree (lineage-23.2) against the Pro1-X tree it forked from (lineage-23.2), applied onto the Pro1-X tree of lineage-24.0, with the Pro1-X's telephony restored. Kernel `kernel/lenovo/sm6115` (pinned commit) built inline; stock S320435 device tree blobs and overlays as prebuilts; Lenovo's files extracted from the S320435 zip into `vendor/lenovo/J606L/` in the source tree only.

**Tech Stack:** LineageOS 24.0 build (Soong, Kati, siso) in the project's Docker container; LineageOS `tools/extract-utils`; Linux 4.19.325 (CAF, `bengal`); fastboot, adb.

**Spec:** `docs/superpowers/specs/2026-11-29-lenovo-tab-p11-lte-design.md`

## Global Constraints

- Product `lineage_J606L`, device `J606L`, `AOSP_DEVICE=J606L PRODUCT_PREFIX=lineage`, variant userdebug.
- Kernel: `pablocpas/android_kernel_lenovo_sm6115` at `7d7755ad12a805fc74709bca4d68377efadb53fa` (branch `j606f-4.19.325`), path `kernel/lenovo/sm6115`.
- Sources read from (downloaded to this session's scratch; fetch again from codeload if gone): Pro1-X lineage-24.0 at `df0ed7482a6592c2fe26ad5b0a94d791f28dc8dd`, Pro1-X lineage-23.2, J606F lineage-23.2.
- Firmware: `/home/vvsosed/Documents/repo2/lenovo-tab/firmware/TB-J606L_S320435_250303_ROW.zip`; untrusted data, own directory, Python with `-I`, `7z` (no `unzip`).
- New state directory `~/aosp/tab/` (unpacked firmware, extraction dump); never commit anything from it.
- `ro.bpf.kver_override=5.10.239`; `PRODUCT_SHIPPING_API_LEVEL := 29`; `super` 12884901888 with group `qti_dynamic_partitions` 6438256640 (system, system_ext, product, vendor).
- Written on the tablet: only `boot`, `dtbo`, `vbmeta`, `vbmeta_system`, `recovery` and `system`, `system_ext`, `product`, `vendor` of slot a (plus formatting `userdata`/`metadata`); `modem`, `dsp`, `bluetooth` of slot b only with S320435's stock images and the user's word (Task 10); never the boot chain, never `persist`, `modemst1`, `modemst2`, `fsg`, `fsc`, never `fastboot flashing lock`.
- Tablet rules: flash or reboot only at the user's word in that message; battery checked first; the serial comes from `TAB_SERIAL` or from the one device whose product is the J606L, and never appears in this repository.
- Charging only while watched until Task 7 has seen the charging code work.
- `BUILD_JOBS=8`; no VM running and `free -g` checked before any build that switches product.
- Never edit a container-side script while its container runs; never a full `repo sync`.
- Proprietary files and the tablet's identifiers stay out of git. **No commits unless the user asks** (project rule): a task's last step records the changed files in the ledger instead.

## Review Focus

- A build of `aosp_tm1709_car` after the tablet's pieces are in the tree must produce the same files: Task 1's baseline and Task 5's comparison.
- `scripts/tab-flash.sh` given a partition outside the allowlist (`persist`, `modem_a`, `xbl_a`, ...) or a battery under 50 % must refuse before running fastboot: Task 6's refusal tests.
- An extraction run on a different firmware (another zip, or a missing image) must stop and name what is missing, never fall back to the J606F's files: Task 2's mismatch test.
- A boot without a SIM card must not crash-loop the phone process or `qcrild`: Task 8's no-SIM check.
- The first boot after the format: `/data` encrypted with the key in `/metadata`, not stuck in recovery: Task 7's check reads `ro.crypto.state` and `sys.boot_completed`.

---

### Task 1: Notebook baseline and the kernel project

**Files:**
- Create: `~/aosp/logs/tablet-port-2026-11-29/notebook-baseline.sha256` (outside git)
- Modify: `manifests/lineage_aosp.xml` (one `<project>`)
- Create: `scripts/sync-projects.sh` (container side: copies the local manifest, `repo sync -c --no-tags --no-clone-bundle --depth=1 PROJECT...`)

**Interfaces:**
- Produces: `kernel/lenovo/sm6115` at the pinned commit in the tree; the baseline file (`sha256sum` lines, paths relative to `out/target/product/tm1709_car/`, over `system system_ext product vendor odm vendor_dlkm system_dlkm`).

- [ ] **Step 1:** Before anything changes in the tree, write the baseline: `cd ~/aosp/out/target/product/tm1709_car && find system system_ext product vendor odm vendor_dlkm system_dlkm -type f -print0 | sort -z | xargs -0 sha256sum > ~/aosp/logs/tablet-port-2026-11-29/notebook-baseline.sha256` (directory made first). Expected: 3744 lines.
- [ ] **Step 2:** Add the kernel project (path, `remote="github"`, `name="pablocpas/android_kernel_lenovo_sm6115"`, `revision` = the pinned commit, `clone-depth="1"` like the others) and write `sync-projects.sh` (refuses without project arguments, calls `revert_project_patches` first and `apply_project_patches` is left to the build, as `sync.sh` does).
- [ ] **Step 3:** `scripts/container.sh -d aosp-sync scripts/sync-projects.sh kernel/lenovo/sm6115`. Expected: exit 0; `git -C $AOSP_SRC/kernel/lenovo/sm6115 rev-parse HEAD` prints `7d7755ad12a805fc74709bca4d68377efadb53fa`; `repo manifest -r` succeeds; no `Android.bp` under the kernel (`find ... -name Android.bp` empty).
- [ ] **Step 4:** Ledger: files changed, the baseline's line count, the kernel's commit.

### Task 2: Firmware unpack and the list of Lenovo files

**Files:**
- Create: `scripts/tab-firmware.sh` (host: unpack the zip's `image/` files `super_1..5.img`, `boot.img`, `dtbo.img`, `recovery.img`, `vbmeta.img`, `vbmeta_system.img` into `~/aosp/tab/S320435/images/`; refuse when the zip's name or any of those entries is missing; write `SHA256SUMS`)
- Create: `device/lenovo/J606L/proprietary-files.txt`, `extract-files.py`, `setup-makefiles.py`

**Interfaces:**
- Consumes: the zip.
- Produces: `~/aosp/tab/S320435/images/*.img` with the mapping super_2 system, super_3 system_ext, super_4 product, super_5 vendor; `vendor/lenovo/J606L/` in the source tree with `J606L-vendor.mk`, `BoardConfigVendor.mk`, `Android.bp`; prebuilt `vendor/lenovo/J606L/prebuilt/dtb/` (the stock dtb, split out of `boot.img` by `tools/bootimg_info.py` or `unpack_bootimg`) and `prebuilt/dtbo.img` (stock).

- [ ] **Step 1: mismatch test.** Run `tab-firmware.sh` on a copy of the zip renamed to another version, and on a zip without `super_5.img`. Expected: both stop with a message naming the problem; nothing under `~/aosp/tab/`.
- [ ] **Step 2:** Run it on the real zip. Expected: the 10 images, `SHA256SUMS`; `super_5.img` ext4 (magic `53ef` at 1080).
- [ ] **Step 3:** Write `proprietary-files.txt`: J606F's list without its section "Kernel modules (stock S320383, kernel precompilado)", plus Pro1-X's sections RIL, IMS, CNE, DPM. Keep only entries whose file exists in the S320435 images (check each path with `debugfs -R 'stat PATH'`); add the J606L files of those subsystems that Pro1-X does not list (compare the images' `vendor/bin`, `vendor/lib64`, `vendor/etc/init` with the list). Record every dropped and added entry with its reason in the ledger.
- [ ] **Step 4:** `extract-files.py` and `setup-makefiles.py` from J606F's, module `('J606L', 'lenovo')`, namespace imports with `device/lenovo/J606L`, J606F's fixups kept where the target blob exists, the dtb/dtbo copied into `prebuilt/`. Run inside the container on the dump. Expected: exit 0, no "missing" line, `vendor/lenovo/J606L/Android.bp` present; `git -C ~/Documents/repo2/lineage_aosp status` shows no file from `vendor/`.

### Task 3: The device folder

**Files:**
- Create: `device/lenovo/J606L/` (everything but Task 2's three files): `AndroidProducts.mk`, `lineage_J606L.mk`, `BoardConfig.mk`, `device.mk`, `Android.bp`, `manifest.xml`, `config.fs`, `*.prop`, `init/`, `configs/`, `rro_overlays/`, `sepolicy/`, `amplifier/`, `power/`

**Interfaces:**
- Consumes: Task 1's kernel path; Task 2's `vendor/lenovo/J606L/J606L-vendor.mk` and `BoardConfigVendor.mk` and prebuilt dtb/dtbo.
- Produces: `breakfast J606L` selects `lineage_J606L`.

- [ ] **Step 1:** Make the merge mechanically: `diff -ruN pro1x-23 j606f` as a patch (without `prebuilt/`, `patches/`, `manifests/`, `README.md`), renamed J606F → J606L, applied with `patch -p1 --merge` onto a copy of Pro1-X 24.0. Expected: every conflict listed; resolve each by keeping 24.0's lines plus Lenovo's intent, and record it in the ledger.
- [ ] **Step 2:** Restore the telephony that J606F removed (it is a Wi-Fi tablet): Pro1-X's telephony packages and `PRODUCT_BOOT_JARS += telephony-ext`, the telephony permission files, `CarrierConfigOverlay`, `TelephonyOverlay`, `config_telephony.xml`, `BOARD_USES_LEGACY_IMS_SEPOLICY := true`, `ENABLE_VENDOR_RIL_SERVICE := true`; the radio entries of Pro1-X's `manifest.xml` that the J606L vendor provides (`@1.4::IRadio/slot1`, `ISap` 1.2, radio config 1.1, the QTI IMS services as found in `super_5.img:/etc/vintf/manifest.xml`).
- [ ] **Step 3:** Kernel lines in `BoardConfig.mk`: `TARGET_KERNEL_SOURCE := kernel/lenovo/sm6115`, `TARGET_KERNEL_CONFIG := vendor/bengal-perf_defconfig vendor/ext_config/j606f.config`, no `TARGET_FORCE_PREBUILT_KERNEL`, `BOARD_KERNEL_IMAGE_NAME := Image.gz`, `BOARD_RAMDISK_USE_LZ4 := true`, `BOARD_PREBUILT_DTBIMAGE_DIR` and `BOARD_PREBUILT_DTBOIMAGE` from Task 2, `TARGET_MODULE_ALIASES` from Pro1-X 24.0 plus the names the stock vendor loads (the J606F's 33 stock module names are the reference). The J606F's command line stays (`video=vfb:...`, `firmware_class.path=/vendor/firmware/awinic`); its switch `J606F_SELINUX_PERMISSIVE` becomes `J606L_SELINUX_PERMISSIVE`, default off.
- [ ] **Step 4:** `device.mk`: `ro.bpf.kver_override=5.10.239` unconditionally, `PRODUCT_SHIPPING_API_LEVEL := 29`, no `PRODUCT_ENABLE_UFFD_GC := false` (the 4.19.325 kernel has userfaultfd), the J606F's `PRODUCT_SOURCE_ROOT_DIRS += -kernel/msm-4.19` and `PRODUCT_IGNORE_ALL_ANDROIDMK` lines adapted to the paths that exist (or dropped where Task 4 shows they are not needed), `inherit-product vendor/lenovo/J606L/J606L-vendor.mk`.
- [ ] **Step 5:** All comments in English. `bash -n` style check is not available for makefiles: Task 4's build is the check. Ledger: the file list.

### Task 4: First build of `lineage_J606L`

**Files:**
- Modify: `scripts/build-aosp.sh` (default targets for a `lineage_` product without `diskimage-vda`: `bacon` plus the separate images; the virtio kernel's Makefile handling only for `virtio`/`tm1709` devices)
- Modify: `scripts/env.sh` (device list comment; nothing else unless the build needs it)

**Interfaces:**
- Produces: in `~/aosp/out/target/product/J606L/`: `boot.img`, `dtbo.img`, `vbmeta.img`, `vbmeta_system.img`, `recovery.img`, `super_empty.img`, `lineage-24.0-*-UNOFFICIAL-J606L.zip`.

- [ ] **Step 1:** `free -g` (at least 50 GB available), no VM running, then `AOSP_DEVICE=J606L PRODUCT_PREFIX=lineage BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh`. Expected at first: a configuration error within 15 minutes. Each error: find the cause, fix it in the device folder (or a patch under `patches/` with its reason, switched so the notebook is not affected), record it in the ledger, run again. A J606F patch is ported only when an error or a boot asks for it.
- [ ] **Step 2:** Expected at the end: exit 0 and the files of the Interfaces block. The build's VINTF check passed (no `check_vintf` error in the log).
- [ ] **Step 3: image checks** with the lenovo-tab tools (`python3 -I tools/bootimg_info.py`, `avb_check.py`, `lp_info.py` from `/home/vvsosed/Documents/repo2/lenovo-tab/`): `boot.img` header 2, the dtb has msm-id 444, `dtbo.img` has "Lenovo P11 LTE PVT" (msm-id 417/444, board-id 34/3), `vbmeta` flags, the sum of `system`, `system_ext`, `product`, `vendor` at most 6438256640 bytes. Expected: all true; record the numbers.

### Task 5: The notebook's build is unchanged

**Interfaces:**
- Consumes: Task 1's baseline.

- [ ] **Step 1:** `free -g`, no VM running, then `AOSP_DEVICE=tm1709_car BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh diskimage-vda otapackage`. Expected: exit 0.
- [ ] **Step 2:** `cd ~/aosp/out/target/product/tm1709_car && sha256sum -c --quiet ~/aosp/logs/tablet-port-2026-11-29/notebook-baseline.sha256` and the same `find` as in Task 1 compared with the baseline's names. Expected: no line printed, no new or missing file. Any difference is a defect of Tasks 1-4: find which tablet piece reaches the notebook and isolate it.

### Task 6: The install tools

**Files:**
- Create: `scripts/tab-flash.sh` (host): `tab-flash.sh [--yes] IMAGE_DIR` checks `fastboot devices` shows exactly the tablet, `fastboot getvar unlocked` is yes, the battery (`getvar battery-voltage` or, from Android, `dumpsys battery` level) is at least 50 %; then, as the stock restore of 2026-11-28 did: in the bootloader `boot_a`, `dtbo_a`, `vbmeta_a` (`--disable-verity --disable-verification`), `vbmeta_system_a`, `recovery_a`, `set_active a`, `reboot fastboot`; in fastbootd `system_a`, `system_ext_a`, `product_a`, `vendor_a`, `-w`, `reboot`. Nothing else is accepted. It prints every fastboot command before running it and needs `--yes` to run any.
- Create: `scripts/tab-check.sh` (host, reads only): the M1 checks over adb (see Task 7) with one line per check, `ok` or `PROBLEM`.
- Create: `docs/lenovo-tab-p11-lte.md`: install (`tab-flash.sh`), the way back (fastboot restore of S320435 as in the lenovo-tab project, then a data format), and what was measured.

- [ ] **Step 1: refusal tests**, with a stand-in `fastboot` earlier in `PATH` that only logs its arguments: a partition outside the allowlist named on the command line, battery 30 %, two devices, `unlocked: no`. Expected: each refused with a message, the log of the stand-in empty.
- [ ] **Step 2:** The same stand-in with good answers and without `--yes`: the commands printed, the log empty; with `--yes`: exactly the commands of the Files line in the log, in that order, each with `_a`.
- [ ] **Step 3:** `bash -n scripts/*.sh`. Expected: no output.

### Task 7: Install and M1 (the user's word needed)

- [ ] **Step 1:** Tell the user what the install formats (all data on the tablet; backup in `/media/SosedData2/Documents/Lenovo Backup/`) and wait for their word. Battery read first.
- [ ] **Step 2:** `tab-flash.sh --yes ~/aosp/out/target/product/J606L`. Expected: `adb -s "$TAB_SERIAL" shell getprop sys.boot_completed` prints 1; `ro.crypto.state` is `encrypted`.
- [ ] **Step 3:** `tab-check.sh`: SurfaceFlinger `GLES: Qualcomm, Adreno (TM) 610`; touch and pen input devices present (`dumpsys input`); Wi-Fi connected after the user picks a network; a sound plays (`dumpsys audio` track and the user's ear); `dumpsys battery` level equals `/sys/class/power_supply/battery/capacity`; camera service lists two cameras; `getenforce` Enforcing; no process restarted more than once since boot (`logcat -b events | grep am_crash`, tombstones). Expected: all `ok`; each `PROBLEM` goes to systematic debugging, a fix, a rebuild (Task 4's command), an update by sideload or Task 10's tool.

### Task 8: M2, LTE data

- [ ] **Step 1: no SIM.** Before the SIM goes in: `pidof qcrild` stable over 60 s, no `am_crash` of `com.android.phone`. Expected: both.
- [ ] **Step 2:** With the user's SIM: `dumpsys telephony.registry` shows `mDataConnectionState=2`, `cmd phone ... ` / `dumpsys connectivity` a mobile network with an address, `ping -c 5 -I rmnet_data0 1.1.1.1` (or the interface named there) answered with Wi-Fi off. Expected: all three.
- [ ] **Step 3:** Ask the user whether M3 (calls and SMS) is wanted; record the answer.

### Task 9: M3, calls and SMS (only if wanted)

- [ ] **Step 1:** IMS registration (`dumpsys ims` or the QTI IMS service state), an SMS sent and received, a call placed, by the user. Expected: all three; otherwise the IMS pieces are replaced (the design's risk: Android 11 `system_ext` IMS jars) and the result recorded.

### Task 10: M4, updates over adb

**Files:**
- Modify: `scripts/notebook-update.py` (accept a USB serial: no `adb connect` when the argument has no `:` and no dot) or Create: `scripts/tab-update.py` when that change does not fit.

- [ ] **Step 0:** Slot b's firmware: only with the user's answer to the design's open question, `modem_b`, `dsp_b`, `bluetooth_b` from S320435's stock images in the bootloader (battery checked); without it M4 stops here.
- [ ] **Step 1:** Build again with one visible change (a property), then the update tool against the tablet at the user's word. Expected: written, the next boot from the other slot (`ro.boot.slot_suffix` changed), the property there, data kept (a marker file in `/data/local/tmp`).

### Task 11: Documentation

**Files:**
- Modify: `README.md` (a status table for the tablet), `CLAUDE.md` (the tablet's section: layout, commands, what was learned, the state directory `~/aosp/tab/`)

- [ ] **Step 1:** Write what was measured in Tasks 4-10, with dates. Expected: every claim there has a ledger line behind it.
