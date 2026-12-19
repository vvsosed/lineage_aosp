# Tests and test tools

Everything that checks this project's scripts, builds and devices, and the instruments those
checks use: stand-in `adb` and `fastboot`, programs that run on a device with `app_process`,
a software webcam, a mouse made of `uinput` events. Each file says at its top what it does and
how it is called; this page says where to look and what each needs.

Until 2026-12-01 these files lived outside git, in the `tools` and `tests` folders under
`~/aosp/logs/<topic>-<date>/` and in `.superpowers/sdd/`. Their results and logs are still in
`~/aosp/logs`; where a document names a results folder, that is where it is. The copies of the
scripts left there are the old ones: use and change the ones here.

## What runs without a device

```bash
scripts/check.sh             # syntax of every script, and the tests that need only this repository (seconds)
scripts/check.sh --tree      # + tests that read the source tree or Lenovo's firmware, or start the build container (2 minutes)
scripts/check.sh --images    # + tests that read the build output (the notebook's car product, the tablet's two)
scripts/check.sh --all       # all three
```

One line per test (`ok`, `FAIL`, or `skip` with what is missing); the exit code is the number
of failures. On GitHub, `.github/workflows/check.yml` runs `scripts/check.sh` without options on
every pull request (Ubuntu 24.04; the logs of failed checks are printed in the job's last step). Run it after a change of a script, of a device folder or of a patch, and before a
commit. On 2026-12-01 the first run of all tests after two days found two that had gone stale
without anyone noticing (`test-tab-flash.sh` and `test-amplifier.sh`: the scripts they test had
changed); that is what the runner is for.

## Programs for the device

`tests/build-dex.sh` compiles every `.java` file here into the `.dex` beside it (`javac` against
the tree's SDK, `d8` from the build output). The `.dex` files are not in git: run it once after
a clone, and after a change of a `.java` file. The scripts push the `.dex` to `/data/local/tmp`
themselves or say where it must be.

There are two `CodecProbe.java`: the tablet's (`tablet/ffmpeg`) is the later one and has more
modes (`all`, `seek`, `player`, `encode`, ...); the notebook's (`notebook/hwdec`) is the one
its scripts were measured with. They were not merged, because the notebook's scripts read the
probe's output and were not run again.

## Before a test touches a device

- **Reads only** in the tables below means: it starts no app, presses nothing and writes
  nothing but its own report. Everything else changes what is on the screen or on the disk.
- **A test VM only** means exactly that: the test taps, creates and deletes files, restarts
  services. Never against the notebook or the tablet.
- Before a test that drives the notebook or the tablet, see that nobody is using it: two
  readings some seconds apart that are equal *and not empty*
  (`dumpsys power | grep lastUserActivityTime`).
- The scripts that write the tablet's partitions (`flash-*.sh`) fall under the rules for
  writing the tablet in `CLAUDE.md`: slot a's build partitions only, never the calibration
  partitions, no erase.
- A camera that is opened switches its light on: no camera test on the notebook without asking.
- The tablet's serial number goes in through `TAB_SERIAL` and is masked in what the scripts
  write. Do not write it into a script.

## The x86_64 PC image (`tests/image/`)

| File | Needs | What it does |
|---|---|---|
| `test-card-write.sh` | `sfdisk` | In `check.sh`: which disks `card-write.sh` takes and refuses (USB, SATA, NVMe; mounted or in use otherwise, too large, 4096-byte sectors), against a stand-in `lsblk`, and what it makes in a file. Writes to no disk |
| `test-intel-pc-image.py [PRODUCT_OUT]` | the build output of `tm1709_car`, `modinfo` | In `check.sh --images`: for 39 network chips and GPUs of Intel NUCs, that a module of the image claims the chip, is loaded, and finds its firmware; and that GRUB's pattern for the GPUs that need the older Vulkan driver fits the kernel's list |

## The notebook and its test VM (`tests/notebook/`)

"VM" is a test VM at `localhost:5555`; the one kept for this is `~/aosp/vm-pw`
(`docs/notes/notebook-power-button.md` says how it is started and restored). ADDRESS is the
notebook's address or `localhost`.

| File | Needs | What it does |
|---|---|---|
| `backlight/policy-check.sh POLICY` | a policy file, `sepolicy-analyze` from the build output | Asks a compiled SELinux policy the six questions of the backlight fix |
| `backlight/verify.sh [ADDRESS]` | notebook, **idle** | Sets three brightness levels and reads the panel: it changes the brightness |
| `battery-sound/verify.sh [ADDRESS] [sound]` | notebook or VM | Battery service, labels, top bar: reads only. With `sound` it opens the Sound screen |
| `camera/camcheck.sh ADDRESS` | notebook or VM | The camera state: reads only, opens no camera |
| `camera/vcam.py SOCKET` | a VM started with a `usb-redir` device | A USB webcam in software (UVC, Motion-JPEG test pattern) |
| `camera/vm-camtest.sh OUTDIR` | VM with `vcam.py`, software rendering | **A test VM only.** Drives the camera app: preview, photo, video against the pattern |
| `camera/pattern.py`, `camera/v4l2grab.c` | PIL; the device | Finds the test pattern in a picture; captures from `/dev/video0` without a camera service |
| `car-map/cardtest.py state\|home\|grid` | VM | **A test VM only.** The map card: task mode, order, how white the card is, after Home or the app list |
| `car-map/vm-card-lost-test.sh [RESTARTS]` | VM at 1920x1080, ImageMagick | **A test VM only.** The map comes back into its card after its task is removed (three times), its app is stopped or killed, the launcher's process ends RESTARTS times (default 10; the fault of 2026-12-18 showed once in 50, so 200 or more to say something about it; a new launcher gets 10 s for its map, and a start of the map that Android gave up is a failure), and after a start that the test makes Android give up (the app's next process frozen in its control group). Stops at the first card without a map and leaves the VM as it is |
| `debugpanel/test-helper.sh`, `debugpanel/test-text.sh` | `g++`; `javac` | In `check.sh`: the service behind the home screen's debug panel, compiled for the PC with stand-ins for `logcat`, `dumpsys` and `pm` (answers, the filter of one app's lines, refusals); how the panel reads log lines, load and crashes |
| `debugpanel/vm-panel-test.sh [OUTDIR]` | VM at 1920x1080, `panelprobe.dex` | **A test VM only.** Every button of the debug panel once, the log screen, day and night, a service that stops; that adb's shell gets no answer from the service |
| `debugpanel/vm-logscreen-test.sh [APK]` | VM at 1920x1080, ImageMagick | **A test VM only** (it starts the launcher anew, which on an image built before 12:21 UTC on 2026-12-18 can cost the map card until the VM restarts). The debug panel's log screen: new lines after Pause, leaving and Continue; the service started anew while paused; an app under test that is not installed (everything, from Info); with the APK of an app that is not installed, the app removed and installed again while the screen is open (another user id) |
| `files/filescheck.sh ADDRESS` | notebook or VM | Which app answers each kind of file: reads only |
| `files/vm-filestest.py OUTDIR [--camera]` | VM | **A test VM only.** Drives the Files app and the Gallery; measures text contrast |
| `files/vm-recorder-play.py OUTDIR` | VM with a recording | **A test VM only.** Plays from the Recorder's list and says which app opened |
| `files/ui.sh NAME` | VM | Screenshot and the texts on the screen with their boxes |
| `hwdec/hwdeccheck.sh ADDRESS` | notebook or VM | Codec stores, the probe's lines, decoders in Android's order: reads only |
| `hwdec/decodetest.sh ADDRESS CLIPDIR` | notebook or VM, clips on the device | Decodes each clip with Android's choice and with `c2.android`; processor time of both codec services |
| `hwdec/playtest.py ADDRESS FILE [SECONDS [SEEK]]` | VM | **A test VM only.** Plays a clip in Gallery, reads the frame numbers from screenshots |
| `hwdec/CodecProbe.java` | `codecprobe.dex`, root on the device | `list`, `decode`, `surface`, `order`, `audio` through MediaCodec |
| `hwdec/c2path.c`, `vatransfer.c`, `vaverify.c`, `ff-configure.sh`, `probe/` | the tree's FFmpeg and libva, built for the notebook | The measurements before the build: the service's code under its seccomp filter, ways to copy a frame out, GPU against software, the probe in a child process |
| `internal-disk/storagecheck.sh ADDRESS` | notebook or VM | Disks, volumes, the NTFS programs, the root service, what Files is offered: reads only |
| `internal-disk/notebook-verify.sh ADDRESS` | notebook | The first boot with the hard disk: reads only, prints no file name of the disk |
| `internal-disk/vm-rootfiles-test.sh` | VM | **A test VM only.** The storage "Android system": creates and deletes files below `/data/local/tmp` |
| `internal-disk/vm-files-storages.py OUTDIR` | VM with the stand-in hard disk | **A test VM only.** Both storages from the Files screen; writes to the stand-in disk |
| `internal-disk/ui.py` | VM | Taps by text through `uiautomator` (used by the two above) |
| `micgain/check-micgain.sh ADDRESS notebook\|vm` | `micgain.dex`; notebook or VM | The gain path end to end; changes the gain for a moment and puts it back |
| `micgain/vm-tests.sh [ADDRESS]` | VM | **A test VM only.** Odd inputs, restarts of the parser and of the audio service |
| `mouse-wheel/vmmouse.py` | any Android over adb | A mouse made with Android's `uinput` tool; notches take a real wheel's path |
| `mouse-wheel/zoomtest.py` | two screenshots | How far the map zoomed, from the water areas (a coastline, within 1.5 levels) |
| `mouse-wheel/healthy.py`, `sidecases.py`, `stucktest.py`, `realtest.py` | VM (`~/aosp/vm-wheel` in their paths) | **A test VM only.** The final runs of 2026-11-18 and the search for the "black map"; run from their own folder |
| `mouse-wheel/notebook-wheel.py` | notebook, **idle** | Writes notches and pointer movements into the real mouse's input device |
| `mouse-wheel/Pinch.java`, `simwheel.py` | `pinch.dex` | Injects a pinch of any shape; the finger distances the handler produces |
| `power-menu/verify.sh [ADDRESS]` | notebook or VM | The power menu's settings and the earlier fixes: reads only, presses nothing |
| `power-menu/vm-test.sh OUTDIR` | VM, `VM_DIR` | **A test VM only.** Presses QEMU's power button and counts the menu's windows |
| `recorder/verify-notebook.sh [ADDRESS]` | notebook | The Recorder, its permissions, who answers Play: reads only |
| `recorder/vm-test.sh`, `after-update.sh` | VM | **A test VM only.** Install, first start, a recording, the list, Play |
| `speech/ttscheck.sh ADDRESS OUTDIR [LANGUAGE...]` | notebook or VM with internet, the source tree and a build output | Does text-to-speech work for an app: installs a small test app (`speech/TtsProbe.java`), has it speak into WAV files, removes it, and looks for sound in the files (`speech/wavcheck.py`). Silent |
| `speech/test-install-speech.sh`, `speech/test-speech-files.sh` | nothing (run by `scripts/check.sh`) | `install_project_speech`: the engine's files reach the tree only complete and with the right checksums; `scripts/speech-files.sh` against a stand-in `adb`: only a complete set of one version, signed by Google, replaces the files |
| `sysmon/moncheck.sh ADDRESS OUTDIR` | notebook or VM | The system monitor: labels, thread, one screenshot of the top bar; reads only |
| `sysmon/vm-montest.sh OUTDIR` | VM | **A test VM only.** Busy loops, screen off and on, a battery by hand |
| `usb-storage/usbcheck.sh ADDRESS` | notebook or VM | USB disks, volumes, mounts, the provider's roots: reads only |
| `usb-storage/stick.sh plug\|unplug NAME [FILE]` | VM, `VM_DIR` | Plugs a disk file into a running VM as a USB stick |
| `wifi/wifi-mon.sh`, `wifi-deep-off.sh`, `wifi-recover.sh` | on the notebook, as root, detached | The driver's complaints into a file; deep power saving off; Wi-Fi brought back (restarts the notebook if that fails) |
| `wifi/soak-wait.py`, `wifi-cycle.py` | notebook | Waits for the end of a Wi-Fi soak; bursts of traffic with idle gaps |
| `wifi/restart-scan.sh ADDRESS --yes [TIMES]` | notebook | **Restarts the notebook**, while its Wi-Fi scans (`wifi/scan-until-restart.sh` runs on the notebook): how long it was away, PCIe errors, init's watchdog |
| `wifi/test-shutdown-module.sh` | kernel stage and build output of `tm1709_car` (run by `scripts/check.sh --images`) | The compiled Wi-Fi module closes its interfaces before the chip sleeps |

## Settings (`tests/settings/`)

| File | Needs | What it does |
|---|---|---|
| `test-settings.sh` | nothing (run by `scripts/check.sh`) | `local.env`, `scripts/env.sh`, `scripts/env_settings.py`, and what `container.sh` mounts and passes on, in a copy of `scripts/` with a stand-in `docker`: a fresh clone stops with a reason before anything is written, the ways people write such a file, the environment wins, Python gets the same values. Fails when a script or test names a folder of one PC |
| `test-first-sync.sh` | nothing (run by `scripts/check.sh`) | `scripts/sync.sh` in an empty folder, and after an interrupted download, with stand-in `repo`, `ccache` and `git-lfs` |
| `test-kernel-patches.sh` | nothing (run by `scripts/check.sh`) | `scripts/build-kernel.sh` compiles the kernel source with this project's patches in it, also when the source arrives only during the stage |

A test that needs the source tree or the build output sources `scripts/env.sh` for `AOSP_SRC`, `AOSP_OUT` and `AOSP_WORK`, and calls `require_source` for the tree.

## Disk space (`tests/space/`)

| File | Needs | What it does |
|---|---|---|
| `test-disk-usage.py` | nothing (run by `scripts/check.sh`) | `scripts/disk-usage.py` against a made-up working folder and stand-in `btrfs`, `docker` and `pgrep`: a file with six names counts once, a disk file with holes by what it occupies, what a VM disk gives back is btrfs's "exclusive", ccache by age, the output by product and architecture (a source folder named `android` is no variant). `--paths`: the exact product name, the product folder from the build's own files and not from the name, a folder shared with another product only with `--shared-folder`. `--hook`: silent above the free-space mark and without a working folder, below it the JSON for a session's start and a notification at its end. No option deletes, and the report still comes without btrfs and Docker |

## Hardware inventory (`tests/hardware/`)

| File | Needs | What it does |
|---|---|---|
| `test-collect-hw.sh` | nothing (run by `scripts/check.sh`) | `docs/hardware/collect-hw.sh` against a stand-in DMI folder, input device list, power supplies, `sudo` and `dmesg`: the folder it picks (placeholder names, Lenovo's machine types), no overwriting of another machine's inventory, nothing private in `hw.txt` (Bluetooth device names, the host name, network addresses, serial numbers in battery names), the kernel-message filter, no password question where `sudo` needs none |

## The tablet (`tests/tablet/`)

| File | Needs | What it does |
|---|---|---|
| `port/test-tab-flash.sh`, `car/test-tab-flash-nobuildprop.sh` | repo | `tab-flash.sh` against stand-in `adb` and `fastboot`: refusals, the commands in order, the product named |
| `port/test-tab-check.sh` | repo | `tab-check.sh` against canned answers of a healthy and a broken tablet |
| `port/test-install-device.sh` | repo | `install_project_device`: the tablet's folder in the tree only for its own builds, its vendor folder `vendor/lenovo/J606L` hidden for the others; `device/shared/products` always, `device/shared/apps` never (`install_project_apps`' folder) |
| `port/test-sync-projects.sh` | repo | `sync-projects.sh` resets never-finished projects before every attempt |
| `port/test-device-folder.sh` | repo | Structure of `device/arm64_tablet/J606L` that needs no build |
| `port/test-amplifier.sh` | repo, `gcc` (the kernel source for one check) | The amplifier library compiled against stand-ins (`amp-test/`): speaker feedback, the speakers' arrangement sent at every start |
| `apps/test-tab-apps.sh`, `apps/test-microg-mk.sh` | repo, `make` | `tab-apps.sh` against stand-ins; `microg.mk` in a stand-in tree |
| `car/axes/axes-test.sh` | tree, `g++` | The sensor service's axis turn (`SensorAxesTurn.h` of patch `frameworks/native/0001`), 27 checks |
| `port/test-stock-dtb.sh` | `~/aosp/tab` (`AOSP_TAB`), `dtc` | `stock-dtb.py` against Lenovo's device trees |
| `port/test-tab-firmware.sh` | Lenovo's firmware zip (`TAB_FIRMWARE_ZIP`) | Refusals of `tab-firmware.sh` |
| `port/test-permissive-switch.sh` | container | The tablet's build switches reach the container |
| `apps/test-install-project-apps.sh` | container (`unzip`): `scripts/container.sh bash $PWD/tests/tablet/apps/test-install-project-apps.sh` | `install_project_apps` unpacks microG's libraries for both architectures |
| `car/test-car-config.sh` | container (Kati, one minute) | The car product's configuration; the tablet's own against `J606L-config-baseline.txt` (the date in `ro.lineage.version` masked). Puts the device folders and microG and Google Maps into the tree, as a build does |
| `port/test-build-outputs.sh`, `test-display-patch.sh`, `test-resource-default.sh`, `test-qos-to-driver.sh`, `test-no-sdm-extension.sh`, `test-enforcing-policy.sh`, `test-iwlan-overlay.sh`, `test-audio-client-wait.sh`, `test-vendor-needed.py` | out (`J606L`) | The tablet's build output: images, the display patches, the policy, the overlays, every vendor library present. Read only |
| `apps/test-microg-image.sh`, `apps/test-tab-apps-real-signers.sh` | out | microG in `/product`; `tab-apps.sh` with the real `apksigner` against a forged APK |
| `ffmpeg/test-ffmpeg-image.sh` | out (`J606L`) | The FFmpeg codec service in the image |
| `car/test-car-image.sh` | out (`J606L_car` and `J606L`) | 71 checks of the car build; `vendorcmp.py` and `effprops.py` compare it with the tablet's |
| `port/test-notebook-unchanged.sh [BASELINE]` | out (`tm1709_car`), a baseline list | The notebook's output byte-identical to a baseline of 2026-11-29: for the day a change must not touch the notebook, not for every run |
| `port/check-needed.py`, `merge-blob-list.py` | Lenovo's dump | How `proprietary-files.txt` was made and checked |
| `car/test-car-tablet.sh OUTDIR` | tablet | The running car build: reads only, one screenshot |
| `car/test-user-switch.py [--log FILE]` | tablet after a restart, or a saved logcat | Did the Driver start by itself: user 10 running within 30 s of the switch (of the last boot in the log), no other activity created or resumed first, unlocked, FallbackHome finished (patch `frameworks/base/0008`). On the tablet it reads the log again for up to 60 s; exit code 100 when it could not read one. Reads only |
| `car/test-car-dialog.sh` | tablet | The car's alert dialog takes the product's layout (`J606LCarFrameworksOverlay` enabled for the Driver, after AOSP's car overlay, and the layout's lookup names it). Reads only |
| `car/dialoglayout.py AAPT2 APK [FILE]` | out | Is a compiled car dialog layout's custom panel below its message panel (used by `test-car-image.sh`) |
| `car/test-car-posture.sh landscape\|portrait` | tablet held still | The accelerometer as Android passes it on: reads only |
| `car/test-car-speakers.sh` | tablet, `adb root`, a silent moment | Plays silence twice and reads the amplifiers' arrangement during playback |
| `car/speakers/StereoTone.java` | `stereotone.dex`, a listener | A low tone left, a high tone right |
| `car/capture.sh OUTDIR` | tablet, `TAB_SERIAL` | Logcat of every boot attempt, for a boot loop |
| `apps/microgcheck.sh`, `apps/appstart.sh OUTDIR` | tablet, `TAB_SERIAL` | microG's state (reads only); starts each installed app once |
| `ffmpeg/test-ffmpeg-tablet.sh BASELINE`, `test-ffmpeg-decode.sh CLIPS`, `make-clips.sh DIR` | tablet, `codecprobe.dex`, the PC's `ffmpeg` | Codec list against a baseline; decoding, seeking, encoding as the shell user; the clips |
| `sound/SoundCheck.java`, `fwrestart.sh`, `fwmeasure.sh`, `awstate.sh`, `awmon.sh` | tablet, root | Is the speaker making sound (through the microphone); the framework restarted with audioserver held back; the amplifiers' registers |
| `apps/flash-own-boot.sh`, `ffmpeg/flash-slot-a.sh`, `sound/flash-logical.sh` | tablet in the bootloader, `TAB_SERIAL` | **Write partitions of slot a** from the build output (boot; all nine; the logical ones). No erase |

## Retired (`tests/retired/sd-card/`)

The tools of the SD card period (2026-11-14 to 2026-11-17, `docs/notes/sd-card-period.md`), kept
because `usbpoke.c` and `evict.c` would find the same fault in another USB reader. Nothing here is
run by `scripts/check.sh`. **`check/wipe_test.py`, `check/stamp.py` and `check/restore.py` write to
the block device they are given; `wipe_test.py` destroys what is on it.** The 32 GB card passed
that test on 2026-11-15 and is not to be tested again.

## Not carried over

Two tests that pinned sentences of the documents of one day (`test-docs-own-boot.sh`,
`test-ffmpeg-docs.sh`: the documents have moved on), and the one-line kernel rebuild of a failed
build (`kmake-k.sh`). They are still in `~/aosp/logs` and `.superpowers/sdd/`.
