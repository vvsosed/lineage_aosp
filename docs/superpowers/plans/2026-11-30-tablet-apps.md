# Tablet apps (microG in the image, five apps by script) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** microG Services and Companion built into `lineage_J606L`'s `/product` with arm64
libraries, and a host script that installs Aurora Store, Google Maps, YouTube, VLC and Firefox
over adb as ordinary apps.

**Architecture:** `install_project_apps` (scripts/env.sh) already puts microG's modules into the
tree for every build; it learns to unpack the arm64 libraries too, and the tablet's `device.mk`
and `BoardConfig.mk` take the two microG modules as the car products do. A new host script
`scripts/tab-apps.sh` checks each app file's checksum and signer against pinned values and runs
`adb install -r` on the one J606L.

**Tech Stack:** bash, Soong/Make product config, adb, apksigner and aapt2 from
`~/aosp/out/host/linux-x86/bin`.

**Spec:** `docs/superpowers/specs/2026-11-30-tablet-apps-design.md`

## Global Constraints

- App files live in `~/aosp/apps/<app>/` with a `SHA256SUMS`; never in git.
- Tablet: slot a only; never `persist`, `modemst1/2`, `fsg`, `fsc`; never `-w`, lock or slot b.
  Battery ≥ 50 % in Android before a flash. The serial is masked in every log (`SERIAL`).
- Never install on any device but the one whose `ro.product.device` is `J606L` (the user's
  phone may be on adb too).
- No uninstall, no `pm clear` of the user's apps; `adb install -r` only.
- Builds: `command free -g` first, `BUILD_JOBS=8`, `AOSP_DEVICE=J606L`.
- An APK is installed only when one of its signer certificates (any scheme) has the pinned
  SHA-256: Maps `f0fd6c5b410f25cb25c3b53346c8972fae30f8ee7411df910480ad6b2d60db83`
  (measured on the file here), YouTube `3d7a1223019aa39d9ea0e3436ab7c0896bfb4fb679f4de5fe7c23f326c8f994a`
  (Google's), Aurora Store, VLC, Firefox: the value read from the first downloaded file and
  checked against a second source where one exists (Task 3).
- The notebook's builds keep working: microG's x86_64 libraries are still unpacked.
- Tests and tools go to `~/aosp/logs/tab-apps-2026-11-30/tests/` (durable, outside git).

## Review Focus

1. Two adb devices (the tablet and the user's phone): `tab-apps.sh` must pick the J606L or
   refuse; never install elsewhere. (Task 4 test.)
2. An app already newer on the tablet (Aurora Store updated it): skipped, not a failure and no
   downgrade. (Task 4 test.)
3. The build's own boot image (`ro.debuggable=0`): microG's Google signature must still be
   granted (the switch is compiled in, not read at run time). (Task 5, after the own boot image
   goes back.)
4. microG arriving on an existing data partition (not a first boot): its default permissions
   and power exemption must still apply. (Task 2 checks on the flashed tablet.)
5. A partial or replaced download: checksum or certificate mismatch refuses that app and the
   others still go in; the exit code says how many were refused. (Task 4 test.)

---

### Task 1: microG with arm64 libraries in the tablet's image

**Files:**
- Modify: `scripts/env.sh` (`install_project_apps`, the microg-lib block)
- Modify: `device/lenovo/J606L/device.mk` (new "microG" block)
- Modify: `device/lenovo/J606L/BoardConfig.mk` (include `device/local/products/BoardConfigLocalApps.mk`)
- Test: `~/aosp/logs/tab-apps-2026-11-30/tests/test-install-project-apps.sh`, `test-microg-image.sh`

**Interfaces:**
- Produces: `$AOSP_SRC/device/local/apps/google/microg-lib/{x86_64,arm64}/*.so`; in the build
  output `product/app/MicrogServicesPrebuilt/MicrogServicesPrebuilt.apk`,
  `product/app/MicrogServicesPrebuilt/lib/arm64/*.so`,
  `product/app/MicrogCompanionPrebuilt/MicrogCompanionPrebuilt.apk`,
  `product/etc/default-permissions/local-google-apps.xml`, `product/etc/sysconfig/local-google-apps.xml`.

- [ ] **Step 1: Write `test-install-project-apps.sh`**: builds stand-in APKs (zips) in a temp
  `AOSP_WORK/apps/{microg,googlemaps}` with `lib/x86_64/a.so`, `lib/arm64-v8a/b.so`,
  `lib/arm64-v8a/c.so`, sets `AOSP_SRC` to a temp dir, sources `scripts/env.sh`, runs
  `install_project_apps`. Asserts: `microg-lib/x86_64/a.so` exists; `microg-lib/arm64/` holds
  exactly `b.so` and `c.so`; a second run unpacks nothing (prints no "unpacked" line); after
  replacing the stand-in microG APK with one of a newer name, both folders are unpacked again.
- [ ] **Step 2: Run it.** Expected: FAIL (no `microg-lib/arm64`).
- [ ] **Step 3: Implement**: unpack `lib/arm64-v8a/*.so` into `microg-lib/arm64` beside
  x86_64; the `.unpacked` marker holds `"<apk name> x86_64 arm64"`, so trees unpacked by the
  old version unpack again once.
- [ ] **Step 4: Run it.** Expected: PASS.
- [ ] **Step 5: Write `test-microg-image.sh [OUT]`** (default `~/aosp/out/target/product/J606L`):
  the five Interfaces paths exist; the count of `lib/arm64/*.so` equals the count of
  `lib/arm64-v8a/*.so` in `~/aosp/apps/microg/com.google.android.gms-*.apk`; no
  `product/app/GoogleMapsPrebuilt`; sysconfig holds `allow-in-power-save package="com.google.android.gms"`.
  Run it. Expected: FAIL (no microG in the tablet's output).
- [ ] **Step 6: Implement the device side**: in `device.mk`, inside
  `ifneq ($(wildcard device/local/apps/google/Android.bp),)`: `PRODUCT_PACKAGES +=
  MicrogServicesPrebuilt MicrogCompanionPrebuilt` and `PRODUCT_COPY_FILES` of
  `device/local/apps/google/microg-lib/arm64/*.so` to
  `$(TARGET_COPY_OUT_PRODUCT)/app/MicrogServicesPrebuilt/lib/arm64/`; a comment with the
  reasons (system app for the network location provider, default permissions, power
  exemption; libraries not unpacked for system apps). `BoardConfig.mk`: `include
  device/local/products/BoardConfigLocalApps.mk`.
- [ ] **Step 7: Build**: `command free -g`, then
  `AOSP_DEVICE=J606L BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh droid bacon`;
  `docker wait aosp-build`. Expected: exit 0, log has `installing microG and Google Maps into the source tree`.
- [ ] **Step 8: Run `test-microg-image.sh` and `test-install-project-apps.sh`.** Expected: PASS both;
  also `for f in scripts/*.sh; do bash -n "$f"; done` silent.
- [ ] **Step 9: Commit** `scripts/env.sh device/lenovo/J606L/device.mk device/lenovo/J606L/BoardConfig.mk`
  ("Tablet: microG in the image").

### Task 2: microG on the tablet

**Interfaces:**
- Consumes: Task 1's build output; `~/aosp/logs/tab-feedback-2026-11-30/tools/flash-logical.sh`.

- [ ] **Step 1: Write `~/aosp/logs/tab-apps-2026-11-30/tests/microgcheck.sh ADDRESS-or-serial`**
  (reads only, masks the serial): `pm path` of both microG packages under `/product/app`;
  `dumpsys package com.google.android.gms` permissions `ACCESS_FINE_LOCATION` granted with
  `GRANTED_BY_DEFAULT`; `dumpsys deviceidle whitelist` holds `com.google.android.gms`; the
  network and fused providers in `dumpsys location` name `com.google.android.gms`; the
  certificates Android reports for `com.google.android.gms` (an `app_process` probe,
  `getPackageInfo(GET_SIGNATURES | GET_SIGNING_CERTIFICATES)`, SHA-256 of each) include
  `f0fd6c5b410f25cb25c3b53346c8972fae30f8ee7411df910480ad6b2d60db83`, the SHA-256 of
  `MicrogUtils.FAKE_SIGNATURE` (computed from the source; Google's certificate, the same as
  Maps' signer). One `ok`/`PROBLEM` line each, exit code = problems.
  Run it on the tablet now. Expected: FAIL (microG not there).
- [ ] **Step 2: Flash**: `TAB_SERIAL=... flash-logical.sh LOG vbmeta_system system system_ext product`
  (the 11:24 UTC system partitions differ by build date only); wait for `sys.boot_completed`,
  `adb root`.
- [ ] **Step 3: Run `microgcheck.sh`.** Expected: 0 problems. Also `scripts/tab-check.sh`
  as before (sound, GPU, Wi-Fi ...).
- [ ] **Step 4: Ledger** the result (no commit: nothing in git changed).

### Task 3: The app files

**Files:** `~/aosp/apps/{aurora,youtube,vlc,firefox}/` with `SHA256SUMS` (outside git).

- [ ] **Step 1: Download** (`curl -fL`, each into its own new folder): Aurora Store's latest
  release APK from its maker (auroraoss.com / its GitLab releases); VLC for Android, arm64-v8a,
  from `get.videolan.org/vlc-android/`; Firefox for Android, arm64-v8a, from
  `archive.mozilla.org/pub/fenix/releases/`; YouTube, arm64-v8a, single APK (not a bundle),
  from APKMirror. If YouTube is offered only as a bundle: Ruling in the ledger, and Task 4's
  script installs that app's split APKs with `adb install-multiple`.
- [ ] **Step 2: Check each**: `sha256sum > SHA256SUMS`; `aapt2 dump badging`: the package name
  (`com.aurora.store`, `com.google.android.youtube`, `org.videolan.vlc`, `org.mozilla.firefox`),
  `minSdkVersion` ≤ 37 and native code including `arm64-v8a` (or none); `apksigner verify
  --print-certs`: YouTube's signers include `3d7a1223…994a`; record the three others' signer
  digests and compare with a second source where one exists (F-Droid's page for Aurora Store and
  VLC lists the signer for developer-signed builds). Expected: every check as stated; a
  mismatch stops this task (the user decides).

### Task 4: `scripts/tab-apps.sh`

**Files:**
- Create: `scripts/tab-apps.sh`
- Test: `~/aosp/logs/tab-apps-2026-11-30/tests/test-tab-apps.sh`

**Interfaces:**
- Consumes: Task 3's folders; pinned digests from Global Constraints and Task 3.
- Produces: `scripts/tab-apps.sh [--dry-run]`; env `TAB_SERIAL`, `TAB_APPS` (default
  `$HOME/aosp/apps`), `APKSIGNER`, `AAPT2` (defaults in `~/aosp/out/host/linux-x86/bin`). One
  line per app: `installed`, `up to date (installed N >= file N)`, or `REFUSED: reason`; exit
  code = number refused; never prints the serial.

- [ ] **Step 1: Write `test-tab-apps.sh`** with a stand-in `adb`, `apksigner` and `aapt2` (as
  `test-tab-check.sh` of the port does; the stand-ins log unexpected calls). Cases: (a) two
  devices, one J606L: installs go to the J606L only; (b) no J606L: exit with an error, nothing
  installed; (c) a wrong signer for one app: that app `REFUSED`, the other four installed, exit 1;
  (d) a checksum mismatch: `REFUSED`, exit 1; (e) installed versionCode equal or higher: `up to
  date`, no `install` call; (f) `--dry-run`: no `install` call; (g) the serial never in the
  output; (h) Maps and YouTube installed after Aurora Store, in the order aurora, googlemaps,
  youtube, vlc, firefox.
- [ ] **Step 2: Run it.** Expected: FAIL (no script).
- [ ] **Step 3: Implement `scripts/tab-apps.sh`**: device choice as `tab-check.sh`; per app
  folder the newest `*.apk` by `sort -V`; checksum against its `SHA256SUMS`; signer digests
  from `apksigner verify --print-certs` (all schemes) against the pin; package and versionCode
  from `aapt2 dump badging`; installed versionCode from `dumpsys package PKG`; `adb install -r`
  (or `install-multiple` per Task 3's ruling); `exec < /dev/null` first.
- [ ] **Step 4: Run it.** Expected: PASS all cases; `bash -n scripts/tab-apps.sh` silent.
- [ ] **Step 5: Commit** `scripts/tab-apps.sh` ("Tablet: install the five apps over adb").

### Task 5: On the tablet, the own boot image, docs

- [ ] **Step 1: Run `scripts/tab-apps.sh --dry-run`, then `scripts/tab-apps.sh`** on the
  tablet. Expected: five `installed`, exit 0; `pm list packages -3` holds the five.
- [ ] **Step 2: Each app starts**: `am start` of its launcher activity, its process up after
  5 s, no `am_crash` for it in the event log. The user tries: a place and a position in Maps, a
  video in YouTube, a film in VLC, a page in Firefox, a search in Aurora Store (Aurora asks to
  allow app installs: the user's tap).
- [ ] **Step 3: The build's own boot image back** on `boot_a` (`fastboot flash boot_a
  ~/aosp/out/target/product/J606L/boot.img` from the bootloader, standing permission), boot,
  the user re-enables USB debugging if asked. Run `microgcheck.sh` again (the signature item
  without root still answers through `app_process` as the shell user). Expected: 0 problems.
- [ ] **Step 4: Docs**: the guide (`docs/lenovo-tab-p11-lte.md`: install of the apps, state
  table rows for microG and the five apps), README tablet table, CLAUDE.md tablet section
  (`tab-apps.sh` in the command list and one item: where the files come from, the pins, that
  Aurora Store updates the apps).
- [ ] **Step 5: Commit** the docs ("Tablet: apps documented").
