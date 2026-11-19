# Microphone gain in the Recorder's settings, through Android's audio service

Date: 2026-11-18. Device: the notebook's car product (`AOSP_DEVICE=tm1709_car`).

## Intent

The user changed the notebook's microphone amplification by hand over adb (`tinymix -D 0 "Internal Mic Boost Volume" N N` and `"Capture Volume" N N`), compared levels, and then asked for "these settings" in the settings menu of the Recorder app (`org.lineageos.recorder`, built into the image since 18:13 UTC on 2026-11-18). Changes made with tinymix are lost at every restart, and adb is not how they want to adjust a recording.

Of two ways offered, **the user chose "through Android's audio service"**: the Recorder stays an ordinary app and uses Android's standard call for audio settings, and the audio service writes the chip. The other way (the Recorder signed with the platform key, a system property and an init script that runs tinymix) was declined.

## Goals

- Two controls in the Recorder's settings dialog, below its two switches:
  - **Microphone boost**: the preamplifier at the built-in microphone, 0 / +10 / +20 / +30 dB on this notebook.
  - **Recording level**: the input stage after it, −17.25 to +30 dB in 0.75 dB steps on this notebook.
- They change the chip itself, so they hold for every app that records, not only the Recorder.
- They are kept across restarts.
- They can be changed while a recording runs (the dialog's two switches stay locked then, as now).
- The Recorder uses public Android API only: `AudioManager.setParameters` / `getParameters`, with the normal permission `MODIFY_AUDIO_SETTINGS`.

## Non-goals

- Gain per app, automatic gain control, noise suppression.
- The headset jack's own boost (`Mic Boost Volume`, pin 0x19).
- A screen in Android's Settings app.
- The VM products (they do not get the parser service or the property).

## Anti-goals (a failure even if the controls work)

- A notebook without sound, or a boot that stalls, because of the new path (see Risks: audioserver waits for the parser without a time limit).
- Dead or wrong controls: on a device whose audio service does not offer a control, the Recorder must hide it, not show a slider that does nothing.
- A changed microphone level on a notebook where nobody has touched the controls: until the user moves a control, the chip starts as today (boost 0, recording level step 50 = +20.25 dB, from the audio service's 80 % rule).

## What is there today (facts, checked on 2026-11-18)

- **The Recorder** (`packages/apps/Recorder`, `app/Android.bp`): `android_app`, `sdk_version: "36"`, default certificate, `product_specific`. It runs as `untrusted_app` and cannot open `/dev/snd/*` or set any property. Settings dialog: `DialogActivity.kt` + `res/layout/dialog_content_settings.xml` (two `MaterialSwitch`es, disabled while recording). Manifest permissions: location, foreground service (+ microphone), notifications, phone state, record audio, wake lock; no `MODIFY_AUDIO_SETTINGS`.
- **The path of an app's audio parameters** (frameworks/av):
  - `AudioFlinger::setParameters` checks `MODIFY_AUDIO_SETTINGS`; with no IO handle it passes the string to every module.
  - `DeviceHalAidl::setParameters` (`media/libaudiohal/impl/DeviceHalAidl.cpp`) takes out the keys it knows (Bluetooth, screen, telephony) and hands the rest to `IHalAdapterVendorExtension.parseVendorParameters`; the resulting `VendorParameter`s go to `IModule.setVendorParameters` of the audio service.
  - `getParameters` goes `parseVendorParameterIds` → `IModule.getVendorParameters` → `processVendorParameters`, which turns the answers back into `key=value` text.
  - **The extension is used only when `ro.audio.ihaladaptervendorextension_enabled` is true**, and then libaudiohal (`DevicesFactoryHalAidl.cpp`) **waits without a time limit** (`AServiceManager_waitForService`) for the service `android.media.audio.IHalAdapterVendorExtension/default` the first time it needs it. Calls after a crash of the service are retried (`callWithRetryOnCrash`).
- **AOSP's example of that service**: `frameworks/av/services/audioparameterparser` (`android.hardware.audio.parameter_parser.example_service`, `system_ext`, user `audioserver`, `class hal`). It registers the service and ignores every key except one. AOSP has **no SELinux policy** for it.
- **The audio service** (`hardware/mainline/common`, directory `interfaces/audio/mainline`; APEX `com.android.hardware.audio`; process `android.hardware.audio.service-aidl.mainline`, domain `hal_audio_default`, user `audioserver`):
  - `ModuleMainline` derives from the reference `Module` (`hardware/interfaces/audio/aidl/default/Module.cpp`), whose `setVendorParameters`/`getVendorParameters` know only the `aosp.*` debug ids and return `EX_ILLEGAL_ARGUMENT` for any other. `ModuleMainline` does not override them.
  - It writes mixers through alsa-lib's simple mixer (`alsa/AlsaMixer.cpp`). At start, for a card without a UCM profile (the notebook's card 0 has none), `InitializeMixer` sets every capture volume to 80 % of its range and skips every control whose name contains "boost".
- **The value types** for `VendorParameter.ext`: `android.media.audio.common.Float`, `Int`, `Boolean` (VINTF-stable, `system/hardware/interfaces/media`); the reference `Module` uses `Boolean`.
- **The chip** (ALC256, `/proc/asound/card0/codec#0`):
  - ADC node 0x08, ALSA control `Capture Volume` (simple element `Capture`): 0-63, step 0.75 dB, 0 dB at step 23, so −17.25 to +30 dB.
  - Pin 0x12 (built-in microphone, fixed), control `Internal Mic Boost Volume` (simple element `Internal Mic Boost`): 0-3, step 10 dB, 0 to +30 dB.
  - **Both microphones share the recording level.** ADC 0x08 takes its input from mixer 0x23 alone, and 0x23 takes every microphone pin (0x18, 0x19, 0x1a, 0x1b, 0x1d, 0x12). There is no "Capture Source" control: the kernel's driver switches between the built-in microphone and a headset microphone in the jack by itself (`Mic Jack` reads Off with nothing plugged in). Android never learns of the jack (its audio policy has only "Built-In Mic").
- **The VM's sound card is an AC97**, not an HDA codec: its controls differ from the notebook's.
- **The extension interface is not VINTF-stable** (`unstable`), so a system_ext service that offers it needs no VINTF entry. The `vendor.audio.` property prefix is already readable by the audio service.
- **The adb copy of the Recorder**: the notebook runs the Recorder installed over adb at 17:44 UTC as an update of the built-in one (`UPDATED_SYSTEM_APP`, same version code 37). Built-in and update have the same version code, so after an image update the data copy stays in charge and a changed built-in Recorder would not run.
- **Android's parsed-manifest cache** (`/data/system/package_cache`) keeps a system app's old manifest when `ro.build.version.incremental` does not change (the item on the Recorder in CLAUDE.md); the new permission is a manifest change.

## Approaches considered

1. **A system property and an init script; the Recorder signed with the platform key.** Less code, no risk to the sound path. Declined by the user.
2. **Through the audio service (chosen by the user).** The Recorder calls `AudioManager.setParameters`; a parameter parser turns the text into vendor parameters; the audio service writes the chip. Within it, where the parser lives:
   - **(a) A small service of this project in `system_ext`, built on AOSP's example (my call).** No change to the framework, and AOSP's intended place for it.
   - (b) Inside the audio service's own process: it would have to declare the interface in the device's VINTF manifest, and the framework's compatibility matrix does not list `android.media.audio`; the build's VINTF check or servicemanager would refuse it.
   - (c) A patch to libaudiohal that passes unknown keys on without a parser: a change on audioserver's own path, which every sound goes through. Rejected.
3. **Digital gain inside the Recorder.** Does not change the chip, and works only for WAV (M4A goes through `MediaRecorder`). Dropped.

## Design

### Part 1: the parameter parser service (new, this repository)

- Source in `device/xiaomi/tm1709/audio/parameter_parser/`, a `cc_binary` with `system_ext_specific: true`, built from AOSP's example: same libraries, its own `ParameterParser` class, its own `.rc` (user `audioserver`, `class hal`, so it is up before audioserver needs it; restarted by init if it dies).
- It registers `android.media.audio.IHalAdapterVendorExtension/default` and translates, for the module scope only:

  | Text key (app side) | Direction | Vendor parameter id | Value |
  |---|---|---|---|
  | `mainline_mic_boost` | set, get | `mainline.mic_boost` | dB, `Float` |
  | `mainline_mic_level` | set, get | `mainline.mic_level` | dB, `Float` |
  | `mainline_mic_boost_range` | get | `mainline.mic_boost_range` | `"min,max,step"` in dB |
  | `mainline_mic_level_range` | get | `mainline.mic_level_range` | `"min,max,step"` in dB |

  Sets are synchronous. Every other key is ignored without an error (other parts of Android send keys of their own through the same path). A value that is not a number is ignored and logged.
- `ro.audio.ihaladaptervendorextension_enabled=true` in the system_ext properties of `device/xiaomi/tm1709/device.mk`, next to the package.
- SELinux, system_ext private policy of this device (`SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS`, new for this repository): a domain and exec type for the binary (`init_daemon_domain`), a service type with `service_manager_type`, its `service_contexts` line, `add_service`, `binder_use`, binder calls between audioserver and the parser, and audioserver's `find` on the service type.

### Part 2: the audio service (patch to `hardware/mainline/common`)

- `ModuleMainline` overrides `setVendorParameters` and `getVendorParameters`. It handles the four ids above and gives every other id to `Module`, so the `aosp.*` debug ids keep working; an unknown id still ends in `EX_ILLEGAL_ARGUMENT`, as today.
- The controls are simple mixer elements of the card that has the built-in microphone. Their names come from vendor properties with this notebook's names as defaults: `vendor.audio.mainline.mic_gain.boost_control` (default `Internal Mic Boost`) and `vendor.audio.mainline.mic_gain.level_control` (default `Capture`). A missing element means no range is reported for it, and a set for it fails.
- Values are in dB, through alsa-lib's dB functions (`snd_mixer_selem_get_capture_dB_range`, `snd_mixer_selem_set_capture_dB_all`), rounded to the nearest step the chip has. The step is (dB range) / (raw range). The answer to a get is the value the chip holds after rounding.
- Persistence: after a set that worked, the audio service stores the value in `persist.vendor.audio.mainline.mic_boost_db` / `mic_level_db`. At its start, after `InitializeMixer`, it applies the stored values. With nothing stored it changes nothing, so the chip starts as today.
- SELinux, vendor policy of this device: a property type for `persist.vendor.audio.mainline.mic_` and `set_prop(hal_audio_default, ...)`.
- One `INFO` log line per change applied (element, dB asked, dB set).

### Part 3: the Recorder (patch to `packages/apps/Recorder`)

- Manifest: `MODIFY_AUDIO_SETTINGS`.
- `dialog_content_settings.xml`: below the two switches, a "Microphone" heading and two labelled Material sliders, each with its value in dB.
- `DialogActivity.kt`: on opening, read the two ranges and two values with `getParameters`. A control without a range is hidden; the heading too when both are. Slider limits and step from the range. A change is sent with `setParameters` when the finger is lifted, then read back, and the slider shows what the chip took. The sliders stay enabled while recording.
- Labels: "Built-in microphone boost" and "Recording level". **The recording level applies to whichever microphone records** (built-in or a headset in the jack, which share the converter), and the boost only to the built-in one. My call: Android and the audio service never see the kernel switch to the jack, so following it would mean watching the jack in the audio service, a larger job with plug and unplug tests. The user can ask for it.
- The Recorder stores no gain values itself: the audio service holds them.
- English strings only.

### Rollout

- Build `tm1709_car` (`BUILD_JOBS=8`; a new product property and a board change repeat the Soong analysis, so no VM runs during it).
- Try it in a VM that runs the notebook's current image (`~/aosp/vm-pw` runs the build of 18:13 UTC, which is the notebook's), installed as an update, before it goes to the notebook. The VM's sound card is a different codec; what it offers decides how much of the function the VM can show (to be checked first). Whatever it lacks, the VM must show: boot completes, sound plays, the parser is registered, audioserver does not wait, a killed parser comes back and audio keeps working, and the Recorder hides controls the VM does not have.
- On the notebook, with the user's word for the install and restart: stop the Wi-Fi watch first; remove the adb copy of the Recorder (`pm uninstall-system-updates org.lineageos.recorder`; recordings stay on shared storage); install; clear the package cache if `ro.build.version.incremental` did not change; check the controls against `tinymix`, then that the values survive the next restart (the user's word again). No recording from the PC.
- Commit when the user asks.

## Risks

- **The parser is on audioserver's start path at every boot**: with this audio service (AIDL version 4) `DeviceHalAidl::initCheck` asks it for `clip_transition_support` each time audioserver starts, under a `TIME_CHECK` (3 s plus 2 s, then audioserver aborts). A parser that never registers would leave audioserver restarting over and over, with no sound. Init starts `class hal` before `class core`, so the parser normally comes first, and a parser that dies is restarted at once. The parser stays trivial and is tried in the VM, including a kill of it. A boot without sound still completes, so GRUB would not fall back to the old slot; the way back is another update over adb, which works without sound.
- Every key that no built-in filter takes now goes through the parser. It must ignore them all, as AOSP's example does.
- Any app with `MODIFY_AUDIO_SETTINGS` (a normal permission) can change the gain. Accepted on a personal notebook.
- The higher the boost, the louder the hiss. That is the user's choice on the slider.

## Left to the builder

Names of the binary, domain and types; layout details of the two sliders; the exact log text; how ranges are formatted beyond "min,max,step".
