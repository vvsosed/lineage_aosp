# Apps for the Lenovo Tab P11 LTE: microG in the image, five apps by script

Date: 2026-11-30. Short design (a small change: it reuses the notebook's microG pieces).

## Intent

The user asked for Aurora Store, Google Maps, YouTube, VLC and Firefox on the tablet
(`lineage_J606L`). They did not say what for; the scope is these five apps and what they need
to run. Maps and YouTube need Google's services, which LineageOS lacks: microG stands in, as
in the notebook's car image.

## Goals

- microG Services and microG Companion are part of the tablet's image (`/product/app`), with
  their native libraries for arm64, permissions from the first start, the battery-saving
  exemption, and Google's signature granted (microG's self-check passes).
- A host script installs the five apps over adb as ordinary apps, from files on this PC, and
  can be run again after a factory reset or for newer files.
- Aurora Store can then update all five (and fetch other Play apps) on the tablet.

## Non-goals

- No Google account is set up from the PC; signing in is the user's, in the apps.
- No online location service in microG (the notebook item on location without GPS: neither
  built-in service knew the area there). The tablet has GPS.
- Google Maps is not built into the tablet's image (it stays in the notebook's car image).
- No Play Store, no Play Integrity, no streaming apps.

## Anti-goals

- An app file whose signer is not its maker's certificate is never installed: YouTube and
  Maps come from a mirror (APKMirror), so the script checks the signing certificate.
- Nothing the user did in the apps is lost by a run of the script (`adb install -r`, never an
  uninstall or `pm clear`), and a flash of a new build leaves the five apps alone.

## Approaches

- **A. Everything in the image.** Survives a factory reset, permissions preset; but every
  update of an app keeps a second copy beside the built-in one, and ~700 MB more per flash.
- **B. microG in the image, the five apps installed by a script** (chosen by the user). microG
  needs to be a system app (network location provider, default permissions, power exemption);
  the apps stay ordinary, Aurora Store updates them, flashes do not touch them.
- **C. All over adb.** No build; but microG then gives no network location, its permissions
  and exemption are set by hand, and a factory reset loses everything.

## The how

- **Image**: the tablet's `device.mk` adds `MicrogServicesPrebuilt` and
  `MicrogCompanionPrebuilt` (modules of `device/local/apps/google`, which
  `install_project_apps` already puts into the tree for every build) and copies microG's
  `lib/arm64-v8a/*.so` to `/product/app/MicrogServicesPrebuilt/lib/arm64/` (Android does not
  unpack a system app's compressed libraries). `install_project_apps` unpacks the arm64
  libraries beside the x86_64 ones; the tablet's board allows ELF files in
  `PRODUCT_COPY_FILES` as the car boards do. `GoogleMapsPrebuilt` stays out of the tablet.
  microG's fake signature works on userdebug builds (`ANDROID_DEBUGGABLE` is compiled in
  although LineageOS makes `ro.debuggable` 0).
- **Files** in `~/aosp/apps/<app>/` with a `SHA256SUMS`, never in git: microG as now;
  Aurora Store, VLC and Firefox from their makers' download pages (arm64 where there is a
  choice); YouTube from APKMirror like Maps.
- **Script** `scripts/tab-apps.sh` (host side): the newest file of each app, its checksum, its
  signer against a pinned certificate (Google's for Maps and YouTube, the others' as first
  downloaded), then `adb install -r`; skips an app whose installed version is the same; the
  serial is masked; reads only otherwise.
- **Order of work**: build and flash microG (standing permission for slot-a partitions), check
  it on the tablet, then run the script.

## Checks

- Build output: both microG apps and their arm64 libraries in `/product`, the permission and
  sysconfig files, no Maps module.
- Script: a stand-in adb (as `test-tab-check.sh` does): right order, a wrong certificate or
  checksum refused, an installed version skipped, no serial printed.
- Tablet: microG's signature check (`dumpsys package` / its self-check), microG as network and
  fused location provider in `dumpsys location`, `tab-check.sh` as before,
  each app starts; the user tries Maps with a position, a YouTube video, a film in VLC, a page
  in Firefox and a search in Aurora Store.

## Left to the builder

The exact download pages and versions; whether YouTube comes as one APK or as split APKs
(then `adb install-multiple` of the base and the arm64 and density splits); the pinned
certificate values.
