# Microphone gain in the Recorder: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Two sliders in the Recorder's settings (built-in microphone boost, recording level) that set the notebook's ALC256 through Android's audio service, kept across restarts.

**Architecture:** The Recorder calls `AudioManager.setParameters/getParameters` with text keys. A new system_ext service (`IHalAdapterVendorExtension`) turns them into `VendorParameter`s for the audio service's `default` module. A patch to LineageOS's mainline audio service writes the mixer through alsa-lib in dB, stores the values in persistent vendor properties and applies them again at its start.

**Tech Stack:** C++ (NDK binder, AIDL `av-audio-types-aidl`, alsa-lib simple mixer), Kotlin (Material `Slider`), SELinux (system_ext private and vendor policy), Soong.

**Spec:** `docs/superpowers/specs/2026-11-18-recorder-microphone-gain-design.md`

## Global Constraints

- Source of every device-side file: this repository (`device/xiaomi/tm1709/`, copied into the tree by the build). Changes to tree repositories go in as patches: `patches/hardware/mainline/common/0001-*.patch`, `patches/packages/apps/Recorder/0001-*.patch`. A patch that adds a file: `git diff --no-index -- /dev/null PATH` run in the repository; check with `git apply --reverse --check`.
- Build: `AOSP_DEVICE=tm1709_car BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh diskimage-vda otapackage`, log `~/aosp/logs/aosp-build.log`. No VM runs while it builds (the Soong analysis needs about 46 GB).
- Text keys (app side): `mainline_mic_boost`, `mainline_mic_level` (set and get, dB), `mainline_mic_boost_range`, `mainline_mic_level_range` (get, `"min,max,step"` in dB).
- Vendor parameter ids (all `android.media.audio.common.Float`, dB): `mainline.mic_boost`, `mainline.mic_level`, `mainline.mic_boost_min`, `mainline.mic_boost_max`, `mainline.mic_boost_step`, `mainline.mic_level_min`, `mainline.mic_level_max`, `mainline.mic_level_step`. (There is no string parcelable in `android.media.audio.common`, so a range is three ids.)
- Number format in text: at most two decimals, trailing zeros and a trailing dot removed (`-17.25`, `30`, `0.75`, `10`, `24.75`).
- Persistent properties: `persist.vendor.audio.mainline.mic_boost_db`, `persist.vendor.audio.mainline.mic_level_db` (same number format). Control-name properties: `vendor.audio.mainline.mic_gain.boost_control` (default `Internal Mic Boost`), `vendor.audio.mainline.mic_gain.level_control` (default `Capture`).
- Expected values on the notebook: level range `-17.25,30,0.75` (raw 0-63, `tinymix "Capture Volume"`), boost range `0,30,10` (raw 0-3, `tinymix "Internal Mic Boost Volume"`). Boot defaults when nothing is stored: level raw 50 (20.25 dB), boost raw 0.
- `ro.audio.ihaladaptervendorextension_enabled=true` only together with the parser service.
- An update of the notebook with a restart needs the user's explicit word; "Go ahead, build it" is not that word. Commit only when the user asks.

## Review Focus

1. A text value that is not a number, or outside the range (`mainline_mic_level=abc`, `=99`): the parser ignores the first, the audio service clamps the second to the maximum; nothing crashes. Test in Task 5, step 4.
2. Keys of other parts of Android reach the parser (`foo=bar`, `screen_state=on`): ignored, no error, parser keeps its pid. Test in Task 5, step 4.
3. The parser dies while Android runs: init restarts it, audioserver's next call works, sound keeps playing. Test in Task 5, step 5.
4. The audio service restarts: the stored values are on the chip again. Test in Task 5, step 5.
5. A device without one of the controls (the VM's AC97 has no `Internal Mic Boost`): no range for it, and the Recorder hides that slider without crashing; a chip value off the slider's grid must not throw in Material `Slider`. Test in Task 5, step 6.

---

### Task 1: Test probe and check script (fails on today's image)

**Files:**
- Create: `~/aosp/logs/micgain-2026-11-18/tools/MicGainProbe.java`, built to `micgain.dex` (reflection only, so `javac --release 17` needs nothing but the JDK; then `~/aosp/out/host/linux-x86/bin/d8 --output DIR MicGainProbe.class`)
- Create: `~/aosp/logs/micgain-2026-11-18/tools/check-micgain.sh`

**Interfaces:**
- Produces: on the device, `CLASSPATH=/data/local/tmp/micgain.dex app_process / MicGainProbe get KEYS` (prints `android.media.AudioSystem.getParameters(KEYS)` verbatim) and `... set KV` (calls `AudioSystem.setParameters(KV)`, prints its return code). Both by reflection; run through `su 0` (root passes `MODIFY_AUDIO_SETTINGS`).
- Produces: `check-micgain.sh ADDRESS notebook|vm` exits 0 only when every check passes; prints one `PASS`/`FAIL` line per check.

- [ ] **Step 1: Write the probe and the script.** Checks for `notebook`: level range is exactly `-17.25,30,0.75`; boost range exactly `0,30,10`; `set mainline_mic_level=25` then get gives `24.75` and tinymix `Capture Volume` reads `56 56`; `set mainline_mic_boost=12` gives `10` and tinymix boost `1 1`; `getprop persist.vendor.audio.mainline.mic_level_db` is `24.75`; finally restores the values read at the start. Checks for `vm`: a level range is present, `set` of its max reads back the max, boost range absent; restores. Every reading must be non-empty before it is compared (an empty answer is a FAIL, never a match).
- [ ] **Step 2: Start the test VM in the notebook's state** (`~/aosp/vm-pw`, build of 18:13 UTC, the notebook's): `setsid -f nohup bash -c 'AOSP_DEVICE=tm1709_car VM_DIR=~/aosp/vm-pw scripts/vm-run.sh --card ~/aosp/vm-pw/disk.img --sata --headless; echo "qemu exit=$?"' > ~/aosp/vm-pw/qemu.out 2>&1 < /dev/null`, wait for `sys.boot_completed`. Record the VM's mixer: `su 0 tinymix -D 0` (AC97 names and ranges) and whether the Recorder is an `UPDATED_SYSTEM_APP` there.
- [ ] **Step 3: Run `check-micgain.sh localhost:5555 vm`.** Expected: FAIL on the range check (empty answer: nothing translates the key yet).
- [ ] **Step 4: Shut the VM down** (`adb -s localhost:5555 shell reboot -p`), so the build can run.

### Task 2: Parameter parser service (system_ext)

**Files:**
- Create: `device/xiaomi/tm1709/audio/parameter_parser/{Android.bp,main.cpp,ParameterParser.h,ParameterParser.cpp,tm1709-audio-parameters.rc}`
- Create: `device/xiaomi/tm1709/sepolicy/system_ext/private/{tm1709_audio_parameters.te,file_contexts,service_contexts}`
- Modify: `device/xiaomi/tm1709/BoardConfig.mk` (SELinux block: `SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS += $(TM1709_PATH)/sepolicy/system_ext/private`)
- Modify: `device/xiaomi/tm1709/device.mk` (new block after the Recorder's: `PRODUCT_PACKAGES += tm1709_audio_parameters`, `PRODUCT_SYSTEM_EXT_PROPERTIES += ro.audio.ihaladaptervendorextension_enabled=true`, with a comment on why both go together)

**Interfaces:**
- Consumes: `aidl::android::media::audio::IHalAdapterVendorExtension` (`frameworks/av/media/aidl/android/media/audio/IHalAdapterVendorExtension.aidl`), `android::AudioParameter` (`libmedia_helper`), `aidl::android::media::audio::common::Float`.
- Produces: service `android.media.audio.IHalAdapterVendorExtension/default`; binary `/system_ext/bin/hw/tm1709-audio-parameters` (module `tm1709_audio_parameters`, `system_ext_specific`, libraries as AOSP's `android.hardware.audio.parameter_parser.example_defaults`); init service `tm1709_audio_parameters` (`class hal`, `user audioserver`, `group audio media`).
- Produces (behaviour), only for `scope.scope == MODULE && scope.instanceName == "default"`, every other scope answers empty:
  - `parseVendorParameters`: `mainline_mic_boost=V` / `mainline_mic_level=V` with V a finite number (`strtof`, whole string consumed) → sync `VendorParameter{id: "mainline.mic_boost"|"mainline.mic_level", ext: Float{V}}`; other keys and bad values are logged at DEBUG and skipped.
  - `parseVendorParameterIds`: `mainline_mic_boost`/`_level` → the id; `mainline_mic_boost_range`/`_level_range` → the three `_min`, `_max`, `_step` ids.
  - `processVendorParameters`: back to `key=value` text in the number format of the Global Constraints; a range only when all three of its ids came back.
  - Bluetooth parse methods: empty result, OK.
- SELinux types: domain `tm1709_audio_parameters` (`domain`, `coredomain`, `init_daemon_domain`, `binder_use`, `add_service`), exec `tm1709_audio_parameters_exec`, service `tm1709_audio_parameters_service` (`service_manager_type`), `binder_call(audioserver, tm1709_audio_parameters)`, `allow audioserver tm1709_audio_parameters_service:service_manager find;`. `file_contexts`: `/(system_ext|system/system_ext)/bin/hw/tm1709-audio-parameters u:object_r:tm1709_audio_parameters_exec:s0`.

- [ ] **Step 1: Write the module, the `.rc`, the policy and the two makefile blocks** as above, starting from AOSP's `frameworks/av/services/audioparameterparser` (without its library-loading path).
- [ ] **Step 2: Syntax check of the repository's scripts** (nothing else to run before the build): `for f in scripts/*.sh; do bash -n "$f"; done`. Expected: no output. The real check is Task 5.

### Task 3: Audio service patch (`hardware/mainline/common`)

**Files (in `$AOSP_SRC/hardware/mainline/common/interfaces/audio/mainline/`, then the patch):**
- Create: `alsa/AlsaMicGain.h`, `alsa/AlsaMicGain.cpp`; `MicGain.h`, `MicGain.cpp`
- Modify: `Android.bp` (the two new `.cpp` in `srcs`), `Properties.h/.cpp` (two control-name fields), `ModuleMainline.h/.cpp` (overrides, member, apply at start)
- Create: `device/xiaomi/tm1709/sepolicy/vendor/{property.te,property_contexts,hal_audio_default.te}`
- Create: `patches/hardware/mainline/common/0001-microphone-gain-as-vendor-parameters.patch`

**Interfaces:**
- Produces in namespace `...mainline::alsa`:
  - `struct GainRange { float min_db; float max_db; float step_db; };`
  - `class MixerGainControl { public: MixerGainControl(int card, std::string element); std::optional<GainRange> Range() const; std::optional<float> Get() const; std::optional<float> Set(float db); };` Opens the card's simple mixer per call (`snd_mixer_open/attach "hw:N"/selem_register/load`, `MixerHandle` from `alsa/AlsaError.h`). Uses the capture volume of the element when it has one (`Capture`), else its common/playback volume (`Internal Mic Boost` has no direction). `Set` clamps to the range, picks the raw value whose dB (`snd_mixer_selem_ask_{capture,playback}_vol_dB`) is nearest (tie: the lower), writes it with `set_{capture,playback}_volume_all`, and returns the dB of that raw value. Step = (max − min) / (raw max − raw min). Missing element: `nullopt` everywhere.
- Produces in namespace `...mainline`:
  - `class MicGain { public: MicGain(const routing::DeviceInventory&, const Properties&); void ApplyStored(); bool Handles(const std::string& id) const; std::optional<VendorParameter> Get(const std::string& id) const; bool Set(const VendorParameter& p); };` Card: that of the first endpoint with `role == DeviceRole::kMic` and the ALSA backend; none → both controls absent. `Set` reads `Float` from `p.ext`, applies, logs `INFO` (`mic gain: '<element>' asked <x> dB, set <y> dB`) and stores `y` in the persistent property; returns false when the value cannot be read or the control is absent. `Get` returns `nullopt` for an absent control (the parameter is then left out, not an error). `ApplyStored` applies the stored values that exist, nothing else.
  - `ModuleMainline::setVendorParameters` / `getVendorParameters` overrides: ids that `MicGain::Handles` go to `MicGain`; the others, if any, to `Module::`; the result is an error only when `MicGain::Set` failed or `Module::` returned one.
  - Constructor body: `mic_gain_.ApplyStored()` after the existing members (the mixer's 80 % initialisation has run in `DeviceInventory::Discover` by then).
- Vendor policy: `vendor_internal_prop(vendor_audio_mic_gain_prop)`; `property_contexts` lines `persist.vendor.audio.mainline.mic_boost_db` and `mic_level_db` → that type, `exact string`; `set_prop(hal_audio_default, vendor_audio_mic_gain_prop)`.

- [ ] **Step 1: Write the four new files and the modifications in the tree.**
- [ ] **Step 2: Make the patch** (`git diff` of the modified files plus `git diff --no-index -- /dev/null` of each new one, under a header that explains the change) and check `git -C $AOSP_SRC/hardware/mainline/common apply --reverse --check PATCH`. Expected: no output, exit 0.

### Task 4: Recorder patch (`packages/apps/Recorder`)

**Files (in `$AOSP_SRC/packages/apps/Recorder/app/src/main/`, then the patch):**
- Modify: `AndroidManifest.xml` (`android.permission.MODIFY_AUDIO_SETTINGS`)
- Modify: `res/layout/dialog_content_settings.xml` (below the switches: heading `micHeading`; groups `micBoostGroup`, `micLevelGroup`, each a label `TextView` (`micBoostLabel`, `micLevelLabel`) and a `com.google.android.material.slider.Slider` (`micBoostSlider`, `micLevelSlider`))
- Modify: `res/values/strings.xml`: `settings_microphone` "Microphone", `settings_mic_boost` "Built-in microphone boost: %1$s dB", `settings_mic_level` "Recording level: %1$s dB"
- Create: `java/org/lineageos/recorder/utils/MicGain.kt`
- Modify: `java/org/lineageos/recorder/DialogActivity.kt`
- Create: `patches/packages/apps/Recorder/0001-microphone-gain-in-the-settings.patch`

**Interfaces:**
- Consumes: the text keys of Task 2.
- Produces in `MicGain.kt`: `data class GainRange(val min: Float, val max: Float, val step: Float)`; `enum class MicControl(val key: String) { BOOST("mainline_mic_boost"), LEVEL("mainline_mic_level") }`; `class MicGain(private val audioManager: AudioManager) { fun range(c: MicControl): GainRange?; fun value(c: MicControl): Float?; fun set(c: MicControl, db: Float): Float? }` (`set` sends, then reads back); `fun GainRange.snap(db: Float): Float` (nearest grid value `min + k·step`, clamped); parsing of `key=value` answers tolerates an empty string and a missing key (→ null).
- `DialogActivity`: on create, for each control with a range: `valueFrom/valueTo/stepSize` from it, value `snap(value ?: min)`, label shows the value (signed, number format of the Global Constraints, e.g. `+20.25`, `0`); listener `Slider.OnSliderTouchListener.onStopTrackingTouch` → `set`, then the slider and label take the read-back value (snapped). Without a range the group is `GONE`; the heading too when both are. Sliders stay enabled while recording.

- [ ] **Step 1: Write the changes in the tree.**
- [ ] **Step 2: Make the patch** (manifest, layout, strings, activity by `git diff`; `MicGain.kt` by `git diff --no-index`) and check it with `git apply --reverse --check`. Expected: exit 0.

### Task 5: Build, then the test VM (the tests of Task 1 pass)

- [ ] **Step 1: Build** (Global Constraints command), in the background. Expected: `exit=0` in the log; `out/target/product/tm1709_car/system_ext/bin/hw/tm1709-audio-parameters` exists; `grep ihaladaptervendorextension out/target/product/tm1709_car/system_ext/etc/build.prop` shows `=true`. On a failure: read the first error, fix, build again.
- [ ] **Step 2: Start `~/aosp/vm-pw` again and install the update**: `scripts/notebook-update.py localhost --reboot`, log `~/aosp/logs/micgain-2026-11-18/update-vm.log`. Expected: `the update is complete`. If the Recorder there is an `UPDATED_SYSTEM_APP`, run `pm uninstall-system-updates org.lineageos.recorder` before the restart (the notebook's order); if `ro.build.version.incremental` did not change, `su 0 rm -rf /data/system/package_cache/*` before the restart.
- [ ] **Step 3: Health.** Expected: boot completes; `service check android.media.audio.IHalAdapterVendorExtension/default` says found; no `avc: denied` with `tm1709_audio_parameters` or `vendor_audio_mic_gain_prop` in `logcat -d` and `dmesg`; no `TimeCheck` abort and one audioserver pid across two reads 30 s apart; sound plays (Play on one of the VM's earlier recordings: the frames written of the output thread in `dumpsys media.audio_flinger` grow); `notebook-check.py localhost` clean.
- [ ] **Step 4: `check-micgain.sh localhost:5555 vm`**. Expected: all PASS. Then the Review Focus inputs by hand with the probe: `set mainline_mic_level=abc` (value unchanged, parser pid unchanged), `set mainline_mic_level=99` (reads back the max), `set foo=bar` and `set screen_state=on` (no error in logcat from the parser, pid unchanged).
- [ ] **Step 5: Restarts.** `su 0 kill` of the parser: init restarts it within seconds, the probe answers, audioserver pid unchanged or back within 10 s. Set the level to a value other than the boot one, `su 0 kill` of the audio service process: after its restart tinymix shows the stored raw value. Then the VM's own restart: same value after boot.
- [ ] **Step 6: The Recorder's dialog**, opened through its settings button (uiautomator node), screenshot: "Recording level" slider present, "Built-in microphone boost" absent, no crash in `logcat -b crash`. Move the slider by a tap at its right end; probe and tinymix show the max. Open the dialog during a recording: sliders enabled, switches disabled.
- [ ] **Step 7: Shut the VM down; write the results** to `~/aosp/logs/micgain-2026-11-18/vm-results.txt`.

### Task 6: Notebook (only after the user's word for the install and restart)

- [ ] **Step 1:** Stop the Wi-Fi watch (task `bq9cs9o1e`), record its uptime and complaints.
- [ ] **Step 2:** `scripts/notebook-update.py 192.168.1.84` (without `--reboot`); delete the Recorder's adb copy as root (`rm -rf` of the `/data/app/~~*/org.lineageos.recorder-*` directory that `dumpsys package org.lineageos.recorder` names as `codePath`; `pm uninstall-system-updates` is refused on the car build: user 0 is not an admin); clear the package cache if the incremental is unchanged (the build's 1795031634 differs from the notebook's 1795024000, so not needed); restart; `notebook-check.py 192.168.1.84`.
- [ ] **Step 3:** `check-micgain.sh 192.168.1.84:5555 notebook`. Expected: all PASS. The dialog shows both sliders (screenshot, after checking the notebook is not in use). Start the next Wi-Fi watch.

### Task 7: Documentation

- [ ] **Step 1:** README: the Sound row and a Status row for this build; CLAUDE.md: the patch count (eleven), an item on the microphone gain path (parser, keys, properties, the start-path risk, the probe), the build-output note. Commit only when the user asks.
