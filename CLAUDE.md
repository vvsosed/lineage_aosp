# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repository is

Operations scripts, device configurations and patches, not an application. From the LineageOS `lineage-24.0` source tree (Android 17), inside a Docker container, they build Android for three machines:

| Machine | `AOSP_DEVICE` | Product | State on 2026-12-01 |
|---|---|---|---|
| QEMU VM (UEFI, GRUB, virtio) | `virtio_x86_64`, `virtio_x86_64_car` | `aosp_vm_x86_64`, `aosp_virtio_x86_64_car` | Built and booted in November; their build output was removed on 2026-11-29, so each needs a full build |
| Notebook, Xiaomi Mi Laptop 15.6 | `tm1709`, `tm1709_car` | `aosp_tm1709`, `aosp_tm1709_car` | The notebook runs the car product from its SSD, updated over adb (last build 12:21 UTC on 2026-12-18: the image that is also for Intel NUCs, with the debug panel on the home screen). The PC product has not been built since 2026-11-14 |
| Tablet, Lenovo Tab P11 LTE | `J606L`, `J606L_car` | `lineage_J606L`, `lineage_J606L_car` | LineageOS products. The tablet runs the car product since 2026-12-01 |

The `aosp_*` products are AOSP products built in the LineageOS tree (stock AOSP apps, LineageOS's framework forks); the `lineage_*` ones are LineageOS products. `*_car` is Android Automotive.

## Where things are written down

This file holds what applies to every task. The history (what was built, measured, went wrong and why) is in one note per topic. **Read the topic's note before working on that topic**; it has the commands, the numbers and the mistakes already made.

| Before working on | Read |
|---|---|
| Any build, the sync, memory, what is left in the build output, disk space and what was removed | `docs/notes/build.md` |
| A patch to the source tree (the list of all forty) | `docs/notes/patches.md` |
| The VM: QEMU's window, GPU address, screenshots, swallowed taps | `docs/notes/vm.md` |
| The notebook's device folder, GRUB entries, reaching it over adb, the touchpad key | `docs/notes/notebook.md` |
| Installing a build on the notebook; slots; which build it ran when; a first boot that ends in recovery | `docs/notes/notebook-updates.md` |
| The notebook's SSD, boot device, EFI partition, `card-write.sh --internal` | `docs/notes/notebook-ssd.md` |
| The same image on other Intel PCs (Intel NUC): drivers, firmware, NVMe, what was tried | `docs/notes/intel-pc.md` |
| The notebook's Wi-Fi (a link that dies after hours) | `docs/notes/notebook-wifi.md` |
| Brightness; SELinux questions to a compiled policy | `docs/notes/notebook-backlight.md` |
| Battery level, the top bar's battery | `docs/notes/notebook-battery.md` |
| Power button and menu; **the test VM `~/aosp/vm-pw`** and its stand-in disks | `docs/notes/notebook-power-button.md` |
| Recorder, microphone gain, who answers an intent, the package cache across updates | `docs/notes/notebook-recorder.md` |
| Webcam, camera app, the software webcam for the VM | `docs/notes/notebook-camera.md` |
| Files app, Gallery, day and night colours on a car build | `docs/notes/notebook-files.md` |
| USB sticks, vold | `docs/notes/notebook-usb-sticks.md` |
| The internal hard disk (NTFS), "Android system" in Files | `docs/notes/notebook-hard-disk.md` |
| Video decoding on the GPU, the FFmpeg codec service, films, AC-3 | `docs/notes/notebook-video.md` |
| The system monitor in the top bar | `docs/notes/notebook-system-monitor.md` |
| The debug panel on the home screen (app under test, live log), its service, the log's size | `docs/notes/notebook-debug-panel.md` |
| The mouse wheel's zoom in Google Maps | `docs/notes/mouse-wheel-zoom.md` |
| A car product: what it must set, Sound screen, shared storage | `docs/notes/automotive.md` |
| The map card (white, red), Organic Maps, `car-map.sh` | `docs/notes/car-map.md` |
| Google Maps and microG as preinstalled apps | `docs/notes/car-google-maps-microg.md` |
| Text-to-speech on a car build (Google's engine, an app of several files) | `docs/notes/car-speech.md` |
| Location without GPS | `docs/notes/location-without-gps.md` |
| The tablet: build, Lenovo's files, flashing, a boot that fails, display, SELinux, telephony, sound, apps, codecs | `docs/notes/tablet.md` |
| The tablet's car product: what a car variant must carry over, cameras, sensors and speakers turned | `docs/notes/tablet-car.md` |
| A USB card reader, wrong data, the boot log service, why `notebook-check.py` exists | `docs/notes/sd-card-period.md` |

For the user: `README.md` (short guide, state of each machine), `docs/notebook.md`, `docs/automotive.md`, `docs/lenovo-tab-p11-lte.md` (the tablet's guide), `docs/lineageos-x86_64-qemu.md` (the VM procedure in detail). Their state tables say what has actually been run: check them before trusting a script, and update them when a step is verified. Designs and plans are in `docs/superpowers/`. `tests/README.md` lists every test and test tool.

**Keeping it this way:** a new finding goes into its topic's note, dated, with what was measured (a new topic gets a new note and a line in the table above). This file gets a line only for a rule or a pitfall that applies beyond its topic. In notes written before 2026-12-01, "the item on X", "next section" and "under Things that have already gone wrong" refer to the topics of the old single file: the table above names the note.

## Rules

**State outside this repository** (next section's table) holds hundreds of GB and hours of work. Do not delete or recreate it without asking. For freeing space there is the skill `cleanup` (`.claude/skills/cleanup/SKILL.md`): measure with `scripts/disk-usage.py`, then remove what the user named. On this PC a session hook says at the start when the working disk has less than `AOSP_FREE_WARN_GIB` (40) GiB free (`docs/notes/build.md`).

**The notebook**
- An update of the notebook with a restart needs the user's explicit word each time ("install", "restart"). Build, test the build as an update in the test VM that runs the notebook's current image, then wait.
- The user's files there (films among them) are read only, with commands that change nothing, and their names are never printed. Nothing is written to its hard disk from the PC, and no tool that repairs (`ntfsfix` without `-n`, `e2fsck -y`) is run on it without the user's word.
- A camera that is opened switches its light on: do not open it from the PC without asking.
- Recovery's screen "Can't load Android system" after an update: "Try again", never the factory reset.
- Never run `vdc volume abort_fuse` by hand: it ends every FUSE mount, shared storage included, until the next boot.

**The tablet**
- Since 2026-11-29 the user lets the build's slot-a partitions be written and the tablet restarted without asking each time: `boot`, `dtbo`, `vbmeta`, `vbmeta_system`, `recovery`, `system`, `system_ext`, `product`, `vendor`.
- **Never `fastboot flashing lock`** (needs EDL afterwards). **Never write, format or erase `persist`, `modemst1`, `modemst2`, `fsg`, `fsc`** (IMEI and calibration). No `-w` and no slot b firmware without the user's word in that message.
- Battery at least 50 % in Android or 3,800 mV in the bootloader; a USB port of the motherboard.
- Both tablet products report the device name J606L, so recovery takes either product's update package over the other and keeps the user data: change products only with `tab-flash.sh --yes`, which erases.

**Any device a person may be using**
- Before driving it (input events, apps, settings, a restart), read twice some seconds apart and see whether it is in use (`dumpsys power | grep lastUserActivityTime`). **A check that compares two readings must first see that a reading is not empty.**
- After a restart that took long, see that `getprop sys.boot_completed` prints 1 before any check: adb answers in recovery too, and a check run there reads like a broken system.

**Private data**
- Never print or write into a file of this repository: the tablet's serial number (scripts take `TAB_SERIAL` and mask it), Bluetooth and Wi-Fi addresses, the Wi-Fi password, names of Wi-Fi networks nearby, operator names, phone numbers, cell identifiers, coordinates, microG's tokens and the Android ID. Radio, Wi-Fi and location logs hold all of these: mask before printing, and search scripts, not logs, when a search need not read logs.
- Lenovo's firmware and the copy of the tablet's calibration partitions never go into git.
- Which online service gets asked (a location service, Google's device registration and SafetyNet in microG) is the user's choice.

**Working here**
- Only one VM runs at a time (all forward port 5555). A VM started from a tool call that only adb looks at gets `--headless`: the window takes the keyboard while the user may be typing. Do not shut the user's VM down for a build without asking.
- Run multi-hour steps with `container.sh -d NAME`, never in the foreground of a tool call. Do not edit a container-side script while its container runs: bash reads a script as it executes it, and the project directory is bind-mounted into the container.
- A patch applies to every device's build: new behaviour is off unless a property of the one product switches it on.
- Commit only when asked, and push only when asked. The repository is public on GitHub (since 2026-12-15), and its `master` takes changes only through pull requests, squash-merged: commit on a branch, never on `master`. A merge needs the user's approval and a passing `check` job (`.github/workflows/check.yml` runs `scripts/check.sh` on each pull request); GitHub does not let an author approve their own pull request, and pull requests opened with `gh` here are the user's, so the user merges them with the ruleset's bypass. Never merge without the user's word. Commits made here take the noreply address in `git config user.email`; a merge made on the website carries the address of the user's GitHub account, which the user accepts in the public history (2026-12-15).

## Commands

```bash
scripts/check.sh [--tree] [--images] [--all]             # syntax and every test that needs no device (tests/README.md)
tests/build-dex.sh                                       # once: the programs that tests run on a device

scripts/disk-usage.py [--paths PRODUCT | --variants arm]  # read only: the working folder by part, product and VM disk; the files of one product
scripts/image-build.sh                                   # build the Docker image
scripts/container.sh                                     # interactive shell in the container
scripts/container.sh -d aosp-sync   scripts/sync.sh          # source sync (hours)
scripts/container.sh -d aosp-kernel scripts/build-kernel.sh  # stage 1: kernel (VM and notebook PC devices only)
BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh   # stage 2: Android -> disk-vda.img
AOSP_DEVICE=virtio_x86_64_car BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh   # Android Automotive, VM
AOSP_DEVICE=tm1709_car BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh diskimage-vda otapackage   # notebook image and its update package
AOSP_DEVICE=J606L BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh       # tablet: lineage_J606L, kernel inline
AOSP_DEVICE=J606L_car BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh   # tablet, Android Automotive
AOSP_DEVICE=tm1709_car scripts/container.sh scripts/build-aosp.sh Aperture   # one module (an app after a change of its code alone: 2 minutes)

scripts/vm-create.sh                                     # VM disks from disk-vda.img (--force wipes the VM)
scripts/vm-run.sh                                        # start QEMU (--gtk, --no-gl, --headless, --serial-log, --card FILE [--sata|--nvme]; --net e1000e|igb; VM_RES=1280x800)
scripts/qmp.py status | screenshot F.png | key down ret | powerdown | quit
adb connect localhost:5555; adb shell reboot -p          # reach the VM; shut it down (QEMU then exits)

scripts/notebook-check.py ADDRESS                        # notebook (VM: localhost): does every system file of the running boot match the build?
scripts/notebook-update.py ADDRESS [--reboot]            # install the update package over adb (the user's word first)
scripts/car-map.sh ADDRESS                               # Automotive: Organic Maps into the map card; with Google Maps there, repair a white or red card
scripts/speech-files.sh ADDRESS                           # Automotive: the text-to-speech engine's files from a VM into ~/aosp/apps/googletts
scripts/card-write.sh IMAGE FILE --size 119G --force     # a disk file of the SSD's size for the VM (or the SSD itself)

scripts/tab-flash.sh ~/aosp/out/target/product/J606L     # tablet: prints the install; --yes does it (ERASES the tablet: -w)
scripts/tab-check.sh                                     # tablet, read only: one line per piece of hardware, exit code = problems
scripts/tab-apps.sh [--dry-run]                          # tablet: Aurora Store, Google Maps, YouTube, VLC, Firefox from ~/aosp/apps over adb
```

To start the VM from a tool call, detach it, and capture QEMU's exit code:

```bash
setsid -f nohup bash -c 'scripts/vm-run.sh --serial-log; echo "qemu exit=$?"' > ~/aosp/vm/qemu.out 2>&1 < /dev/null
```

Boot is complete when `adb shell getprop sys.boot_completed` prints 1 (first boot 3.5 minutes, later 25-35 seconds). That alone does not prove the screen works: also check `adb shell dumpsys SurfaceFlinger | grep GLES:` (must name `virgl`, not `llvmpipe`) and look at `adb exec-out screencap -p > shot.png`.

Watching a detached step (logs go to `~/aosp/logs/NAME.log`; the container is kept after exit so its exit code can be read):

```bash
docker inspect -f '{{.State.Status}} exit={{.State.ExitCode}}' aosp-build
docker wait aosp-build        # blocks until it exits; run this in the background to be notified
```

`repo sync` prints progress only to a terminal, so `aosp-sync.log` stays nearly empty. For progress, count finished repositories with a dry run of the reset script (it removes nothing without `--apply`):

```bash
scripts/container.sh bash -c 'cd "$AOSP_SRC" && repo list --all' > /tmp/repo-list.txt
scripts/reset-unfetched.py --list /tmp/repo-list.txt
```

The size of `.repo` alone is not a reliable indicator: on 2026-11-14 most of its growth was unwanted full-history data (`docs/notes/build.md`).

Real verification still means running the step and reading its log: `scripts/check.sh` covers the scripts and the build output, not a device.

## Architecture

### Host side and container side

- **Host:** `image-build.sh`, `container.sh`, `check.sh`, the VM scripts (`vm-create.sh`, `vm-run.sh`, `qmp.py`), the notebook's (`card-write.sh`, `card-check.py`, `notebook-check.py`, `notebook-update.py`, `notebook-firmware.sh`, `car-map.sh`, `speech-files.sh`) and the tablet's (`tab-firmware.sh`, `tab-flash.sh`, `tab-check.sh`, `tab-apps.sh`).
- **Container:** `sync.sh`, `sync-projects.sh`, `build-kernel.sh`, `build-aosp.sh`, `tab-extract.sh`. They call `require_container` and refuse to run on the host.

`scripts/env.sh` is the single source of paths and settings; every script sources it, and the Python scripts ask it through `scripts/env_settings.py`. The folders of one PC are in `local.env` (git ignores it; template `local.env.example`), which `env.sh` reads; the environment wins over it. `AOSP_ROOT` has no default: whatever touches the source tree calls `require_source`. No script or test names a folder of one PC (`tests/settings/test-settings.sh` looks for it). In the tool shell: `"$(scripts/env_settings.py AOSP_SRC)"`. `container.sh` mounts the directories at **identical paths** inside the container and passes settings in with explicit `-e` flags. A new environment variable that a container-side script reads must be added to the `args` list in `container.sh`, or it silently never arrives.

### What the build puts into the source tree

`build-aosp.sh` (and `build-kernel.sh`) change the tree in three ways, all from `env.sh`. Edit the files here, never in the tree.

- **Device folders**: `install_project_device` copies every folder `device/*/*` of this repository (except `device/shared/apps`, the next item's) into the tree with `rsync --delete`. The folders in `OWN_DEVICE_ONLY` (the tablet's two) are there only while their own device or its `_car` variant is built; all others always.
- **Apps**: `install_project_apps` copies `device/shared/apps/google/` with microG's and Google Maps' APK files from `~/aosp/apps` and unpacks microG's native libraries; with a file missing it removes the tree copy. `install_project_speech` does the same for Google's text-to-speech engine (`device/shared/apps/googletts/`, four files that must match their `SHA256SUMS`).
- **Patches**: `apply_project_patches` applies `patches/<repository path>/*.patch` with `git apply`. A patch that is already in is recognised by its copy in `$AOSP_SRC/.project-patches`, or without one by `git apply --reverse --check`; one that no longer applies stops the build. A patch file may be edited or removed here: the build first takes out the version that went in. After a change of a patch's explanation only, copy the file over its record in `.project-patches`, or the next build re-applies it and recompiles that code, and stops if a later patch of that repository touches the same lines (`docs/notes/patches.md`). A patched file shows as modified in `git -C $AOSP_SRC/<repository> status`; that is expected.
  - A patch that adds a file: `git diff` leaves an untracked file out; `git diff --no-index -- /dev/null PATH`, run in the repository, prints it in the form `git apply` takes (and exits with 1, which stops a `&&` chain).

`sync.sh` calls `revert_project_patches` and `kernel_source_show` first, so `repo sync` finds the tree clean. **Projects that this repository adds to the tree** are in `manifests/lineage_aosp.xml`, each pinned to a commit; `sync.sh` copies it to `$AOSP_SRC/.repo/local_manifests/` before every sync.

### Where the state lives (outside this repository)

| Path | Contents |
|---|---|
| `$AOSP_SRC`, that is `AOSP_ROOT` of `local.env` + `/lineage-24.0` | Source tree, on an HDD |
| `~/aosp/out` | Build output (`AOSP_OUT`), on the NVMe system disk. `container.sh` mounts it at `$AOSP_SRC/out`; the build uses the relative default `out`. On 2026-12-01 it holds `aosp_tm1709_car`, `lineage_J606L` and `lineage_J606L_car` (295 GB; what it holds now: `scripts/disk-usage.py`): any other product is a full build |
| `~/aosp/ccache`, `~/aosp/home` | ccache, container `$HOME` |
| `~/aosp/logs` | Step logs (`NAME.log`) and one folder per piece of work with its results (`<topic>-<date>/`) |
| `~/aosp/vm`, `~/aosp/vm-pw` | The PC VM: `vda.qcow2` (system), `vdb.qcow2` (userdata), `OVMF_VARS.fd`, sockets, logs; the test VM that follows the notebook's builds |
| `~/aosp/apps` | APK files that are downloaded, not built, with their `SHA256SUMS` |
| `~/aosp/tab` | The tablet: Lenovo's firmware S320435, the debug boot and recovery images (`debug-boot/README.txt`), the images of earlier builds. Lenovo's files, never into git |

### Why the build has two stages

This applies to the `aosp_*` products (VM and notebook). The tablet's LineageOS products build their kernel inline and have no kernel stage.

- `vendor/lineage/build/envsetup.sh` exports `LINEAGE_BUILD` only when the product name starts with `lineage_`. Device makefiles branch on it.
- Inline kernel building is enabled only when `LINEAGE_BUILD` is set (`device/mainline/common/optional/options.mk`, and `BoardConfigKernel.mk` is included only for LineageOS builds).
- `device/virt/virtio-common/device-common.mk` picks "source built kernel" whenever `kernel/virt/virtio/Makefile` exists, and otherwise a prebuilt from `device/virt/kernel-virtio/<version>/<arch>/`. The other device makefiles test the same file.
- `vendor/lineage/build/tasks/kernel.mk` is read for every product and tests for the *directory* `kernel/virt/virtio` instead. It is switched off for this project's AOSP products with `TARGET_NO_KERNEL_OVERRIDE := true` (in `device/shared/products/aosp_in_lineage_tree.mk`).
- `vendor/lineage/build/tasks/build-manifest_xml.mk` runs `repo manifest -r` during every build. It fails if the directory of any repository in the manifest is missing, so the kernel source cannot simply be moved away.

So `aosp_*` products need a prebuilt kernel and need the kernel source's `Makefile` to be absent while the directory stays:

1. `build-kernel.sh` runs `breakfast $AOSP_DEVICE` (LineageOS product; roomservice fetches the device trees and dependencies), builds `m prebuilt-kernel-repo`, and copies the result to the device's `TARGET_PREBUILT_KERNEL_DIR` under `device/virt/kernel-virtio/` (`6.18/x86_64/` for the VM, `6.18-tm1709/x86_64/` for the notebook). About 13 minutes on this machine. The car devices use their PC device's kernel.
2. `build-aosp.sh` renames `kernel/virt/virtio/Makefile` to `Makefile.parked` (`kernel_source_hide` in `env.sh`; `build-kernel.sh` and `sync.sh` call `kernel_source_show` to rename it back), then selects the product (`$AOSP_PRODUCT`, by default this project's `aosp_vm_x86_64`, a wrapper around upstream's `aosp_virtio_x86_64`) with `TARGET_PRODUCT` / `TARGET_RELEASE` / `TARGET_BUILD_VARIANT` and an empty `LINEAGE_BUILD`. It does not use `lunch`, because LineageOS's `lunch` runs roomservice (network access, may sync projects); `lunch` has not been tried with the Makefile hidden.

`TARGET_RELEASE` comes from `vendor/lineage/vars/aosp_target_release` (`cp2a` on 2026-11-14). `PRODUCT_PREFIX=lineage` makes `build-aosp.sh` restore the Makefile and build the LineageOS product instead; that was the agreed fallback, and it was not needed: the AOSP product builds and boots.

### How the devices are layered

- **This project's folders are named by machine, not by maker** (since 2026-12-15; until then `device/local`, `device/xiaomi` and `device/lenovo`, the names that commits and the plans in `docs/superpowers/` of before that day use): `device/vm` (the VM's car device and its PC product, `products/aosp_vm_x86_64.mk`), `device/x86_64_pc` (the notebook), `device/arm64_tablet` (the tablet; its Lenovo files keep the maker's name, `vendor/lenovo/J606L`, which `extract-files.py` and `OWN_DEVICE_VENDOR` in `env.sh` name), and `device/shared` (what several machines' products use: `products/` with `aosp_car.mk`, `aosp_in_lineage_tree.mk`, `BoardConfigLocalApps.mk` and the overlays in `rro/`; `apps/google`, microG and Google Maps). The "Local" in `BoardConfigLocalApps.mk`, `CarServiceOverlayLocal`, `CarLauncherMapOverlayLocal`, `local-google-apps.xml` and the package `com.android.car.carlauncher.rro.localmap` is from `device/local` and stays: module and package names are installed paths and identities on the devices.
- **Notebook** (`device/x86_64_pc/tm1709/`): a thin layer over `device/virt/virtio_x86_64` (its `device.mk` and `BoardConfig.mk` include the virtio ones). `androidboot.hardware` stays `virtio`; only the fstab is replaced.
- **Other Intel PCs** (`device/x86_64_pc/intel_pc/`): not a device, a kernel fragment, a module list and firmware that the notebook's device includes, so that one image serves both. A module that is not in `BOARD_VENDOR_KERNEL_MODULES_LOAD` is never loaded, hardware or not.
- **Car variants** (`device/vm/virtio_x86_64_car/`, `device/x86_64_pc/tm1709_car/`, `device/arm64_tablet/J606L_car/`): a product makefile and a `BoardConfig.mk` that includes the base device's. Separate devices so that the output goes to its own `out/target/product/<device>/`.
- **Tablet** (`device/arm64_tablet/J606L/`): a full LineageOS device folder with Lenovo's vendor files (`vendor/lenovo/J606L`, extracted from the firmware) and its own kernel (`kernel/lenovo/sm6115`, in the manifest).
- **Product makefiles are read parent first, and inherited files in alphabetical order of their paths.** A variable that inherited files test must be set before the inherit line (`PRODUCT_IS_AUTOMOTIVE := true` as the first line; `TARGET_HEALTH_HAL`, `SYSTEM_OPTIMIZE_JAVA`, `DEVICE_PACKAGE_OVERLAYS`), and whatever those files assign with `:=` cannot be overridden afterwards. Of two `PRODUCT_COPY_FILES` entries for one path the first wins.
- **The build writes an install rule for every module of the tree, in the product or not**: two modules must never install the same path (Kati stops after four minutes).

### Image and VM

- `m diskimage-vda` (defined in `device/virt/virt-common/build/tasks/01-diskimage.mk`) produces a complete 13 GiB A/B disk image with GRUB. This replaces the LineageOS wiki's installer-and-Recovery flow. The installer `.img` (`m espimage-install`) remains the fallback; the ISO targets exist only for LineageOS products.
- The guest expects the system disk as `vda` and the whole of `vdb` as userdata, which Android formats on first boot. The notebook's image goes onto one disk instead (`card-write.sh` appends `bootlog` and `userdata`), in the VM with `vm-run.sh --card FILE --sata`.
- `vm-run.sh` also exposes a QMP socket, an Android shell console socket (first virtio console) and a logcat file (second virtio console, crash reports only) in `$VM_DIR`.
- `vm-run.sh` pins every PCI address (GPU at `00:01.0`, the rest from `00:04.0`), and defaults to the SDL window with `xres`/`yres` from `VM_RES`. Both are there for reasons in `docs/notes/vm.md`; do not simplify them away.

## Pitfalls that apply everywhere

Each of these cost time at least once. The note named in brackets has the story.

**The tool shell and the host**
- **The tool shell is zsh**, which does not word-split unquoted variables: use arrays when composing commands. The scripts themselves are bash. **`cp` there asks before it overwrites** (it stands for `cp -i`), and a tool call then waits until it times out: use `command cp -f`. `grep` on this PC is ugrep and prints nothing for `-c` on a binary file.
- **`pkill -f` and `pgrep -f` match their own command line**: inside `adb shell su 0 sh -c "..."`, or in one command line with anything else that holds the name, they hit the shell that runs them. Write the pattern as `wifi-mo[n].sh`, keep the name out of the rest of that command, or ask `ps -eo pid,comm`. [notebook-wifi, notebook-camera]
- **A bash script fed to `bash` on its standard input, with `adb shell` inside, runs only up to the first `adb shell`**: adb reads the rest of the script. Start such scripts with `exec < /dev/null`.
- Unauthenticated GitHub API calls are limited to 60 per hour (roomservice uses the API: read upstream files through `raw.githubusercontent.com`). The connection is about 4-5 MiB/s.
- Unix socket paths must be under 108 bytes: `VM_DIR` has to be a short path.

**adb and Android**
- **Android's `grep` has no `\|`.** On the device `grep 'a\|b'` matches nothing and `grep -c` prints 0, with no error (toybox with bionic's regex; checked on 2026-11-16). Use `grep -E 'a|b'` there, or filter on the host. An empty result from such a pattern was read as "no errors in the kernel log" once.
- **`adb root` does nothing in the AOSP products** (LineageOS's `adbd` asks the missing `adbroot_service`): use `adb shell su 0 COMMAND`; adb needs no authorization there. The tablet's LineageOS products have no `su`; `adb root` works on a debuggable boot and can leave adb `unauthorized` until the dialog on the tablet is accepted. [tablet]
- On a car build the system user is headless and the screen belongs to user 10: `am start --user 10`, `cmd overlay list --user 10`, `pm grant --user 10`.
- `adb connect` exits with 0 on failure and says "already connected" for a dead connection: disconnect first. With two adb devices attached use `adb -s`.
- **`adb shell` does not return while a background loop that it started runs**, its input and output redirected or not: `adb shell "su 0 sh -c '(while ...; done) < /dev/null > /dev/null 2>&1 &'"` came back only when the loop ended (2026-12-18; a subshell with one plain command came back at once). Start such a loop with `setsid sh -c "..."`. [car-map]
- **`adb shell input tap` can be swallowed without an error** (a dimmed screen; the VM window's mouse pointer over the target): send `KEYCODE_WAKEUP` first and check that what the tap should start was started. `uiautomator dump` shows the app's window only, and writes nothing while the screen keeps changing: remove the old file before every dump. [vm, notebook-files]
- A `logcat -d | grep -c PATTERN` over adb counts one too many when adbd logs the command itself. An activity name with `$` must be single-quoted inside `adb shell`.
- **`ro.build.date` does not change in an incremental rebuild** (the car VM image rebuilt at 11:55 UTC on 2026-11-16 with the storage patch still said 11:33:59, the time of the build before it): do not use it to tell whether an image has a change; look for the change itself. Android keeps its parsed manifests of system apps across an update while that date stays: after a change of a system app's manifest alone, clear `/data/system/package_cache` before the restart. [notebook-recorder]
- An `adb install -r` of a system app's APK leaves a copy under `/data/app` that hides the copy of a later image: delete that directory as root and restart. [notebook-files, notebook-recorder]
- `cmd battery set`: the level before `present 1`, or Android shuts the VM down at level 0. [notebook-battery]

**Building**
- **`BUILD_JOBS=8`, and `command free -g` first** (64 GB RAM, no swap to speak of). The Soong analysis needs about 46 GB after a switch of product, and again after a change of the board configuration, a product property, the package list or an `Android.bp`: shut the test VM down before such a build. A build of one app after a change of its code alone is light. The tablet's analysis runs under `SOONG_BUILD_GOMEMLIMIT`. KDE's file indexer reads `~/aosp/out` after every build and held 10.7 GB while it did (2026-12-01): it shows in `free`. [build, tablet]
- **`OUT_DIR` must not be set**; an interrupted sync silently turns into a full-history download unless `sync.sh` runs. [build]
- A missing source file of `PRODUCT_COPY_FILES` stops the build at the packaging step, after the analysis.
- A build of the notebook's product replaces the image and the update package in the build output: copy what a later test needs first. `notebook-check.py` compares with the build output and reports wrong files that are not wrong whenever the output is ahead of the device.

**Testing**
- **A boot that completes is not proof of a good boot**: run `scripts/notebook-check.py ADDRESS`, look at the screen, read the kernel log for refusals. The system partitions have no verity.
- **Try every notebook build as an update in the test VM that runs the notebook's current image** before it goes to the notebook; a first boot from a freshly written disk differs from every later one, and an update differs from both. `PRODUCT_COMPRESSED_APEX := false` must stay for that reason. [sd-card-period, notebook-updates]
- **A test that runs the scripts with no settings must first prove that they find no source tree, and stop if they do.** On 2026-12-17 the first run of `tests/settings/test-settings.sh`, against the `env.sh` whose default was still the real disk, took all the patches and the installed microG folder out of the real tree.
- **Test a guard in the case it guards against.** Two builds went by before vold's guard for the system disk was run with the system on USB. [notebook-usb-sticks]
- **A test of a vendor service's code outside the service proves nothing about SELinux**; only the service in its own domain on the real hardware does. The VM has no Intel GPU, no backlight, no battery, no thermal zone, no real camera. [notebook-video]
- **When a picture in the VM disagrees with the app's state, read `$VM_DIR/qemu.out` first**: a rejected drawing command freezes that window for the rest of the boot (Google Maps' place cards, the camera's preview). Camera tests need `--no-gl`. [vm, notebook-camera]
- **After adding an app that answers `VIEW`, ask who answers every type that an app of the image really sends, wildcards included**, and test from the app the user uses. [notebook-files]
- A fix is not a fix because a synthetic test passes; say what was measured where, and what only the user has seen.
- **Check which image is on the notebook** before testing there: `getprop ro.product.name` gives the product (`aosp_tm1709` or `aosp_tm1709_car`), and for a disk written on this PC `journalctl -t sudo | grep card-write` shows the path (a write from the notebook's live system leaves no trace here).

## Decision points during the Android build

Configuration errors appear in the first 10-15 minutes, before the long compile.

| Symptom | Response |
|---|---|
| `NO KERNEL` or `overriding commands for target .../kernel` from `vendor/lineage/build/tasks/kernel.mk` | The product does not inherit `device/shared/products/aosp_in_lineage_tree.mk` (which sets `TARGET_NO_KERNEL_OVERRIDE := true`) |
| `overriding commands for target ...` for a file of the image | Two modules or two copy rules install the same path |
| Out of memory, or the machine becomes unresponsive | `docker stop -t 90 aosp-build`, then re-run with `BUILD_JOBS=8` (or 6); a stopped build resumes where it was |
| Mesa rejects meson (needs 1.4 or newer; the image has 1.3.2) | Install a newer meson in the image with pip |
| Other AOSP-product-only failures after a few fix attempts | `PRODUCT_PREFIX=lineage`, and tell the user |

A VM build that resumes with nothing to compile still takes about 10 minutes (analysis, then the images).
