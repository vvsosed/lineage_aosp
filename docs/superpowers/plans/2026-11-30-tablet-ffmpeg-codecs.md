# Tablet FFmpeg Codec Service Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Xvid (MPEG-4 Part 2 with B-frames), MPEG-2, AC-3, ALAC and MP2 decoded by LineageOS's FFmpeg Codec2 service on the Lenovo Tab P11 LTE, with Android switched to its AIDL Codec2 interface.

**Architecture:** The vendor APEX `com.android.hardware.media.c2.ffmpeg` (already built for the notebook from `external/ffmpeg_codec2`) goes into the tablet's vendor partition; `media.c2.hal.selection=aidl` makes Android 17 talk to it; a codec list in `/product/etc/media_codecs_c2.xml` exposes only the five components the tablet lacks. Then all of slot a is written from one build and checked on the tablet.

**Tech Stack:** Android build makefiles, Codec2 XML, bash test scripts, `CodecProbe` (Java, run with `app_process`), ffmpeg on the PC for test clips, fastboot.

**Spec:** `docs/superpowers/specs/2026-11-30-tablet-ffmpeg-codecs-design.md`

## Global Constraints

- Build: `command free -g` first; `AOSP_DEVICE=J606L BUILD_JOBS=8 scripts/container.sh -d aosp-build scripts/build-aosp.sh`.
- Writing slot a's build partitions and their restarts: standing permission. Never `flashing lock`, never `persist`, `modemst1`, `modemst2`, `fsg`, `fsc`, no `-w`, nothing to slot b.
- Battery before writing: Android ≥ 50 %, bootloader ≥ 3,800 mV.
- The serial is masked (`sed "s/$S/SERIAL/g"`) in every saved log; print only the properties needed.
- The user's files are read only and their names never printed. Test files go to `/data/local/tmp` only and are removed afterwards.
- Do not drive the tablet's screen while the user uses it.
- Tests and logs: `~/aosp/logs/tab-ffmpeg-2026-11-30/` (`tests/` for scripts, outside git).
- Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. VLC's own timestamps and seeking with `c2.ffmpeg.mpeg4.decoder` (VLC's AVI demuxer and packetizer, not Media3's): smooth picture after a seek. Covered only by the user's playback (Task 3).
2. Camera video recording after the switch: the encoder MediaRecorder picks for `video/avc` must still work. Task 2's decode test encodes with the first `video/avc` encoder of the list, and with `c2.android.avc.encoder`.
3. Sound in ordinary apps after the switch (Android's own MP3 or AAC decoders now through the AIDL store). Task 2 decodes MP3 with `c2.android.mp3.decoder`.
4. A format of the five that no player of the user's has tried yet (MP2, MPEG-2). Task 2 decodes both.
5. A service that dies while listing, which empties the whole codec list (the notebook, 2026-11-20). Task 2's list test compares the full list with the one before.

---

### Task 1: The image

**Files:**
- Create: `device/lenovo/J606L/configs/media/media_codecs_ffmpeg_c2.xml`
- Modify: `device/lenovo/J606L/device.mk` (the `# Media` block, about line 234)
- Test: `~/aosp/logs/tab-ffmpeg-2026-11-30/tests/test-ffmpeg-image.sh`

**Interfaces:**
- Produces: `out/target/product/J606L/{boot,dtbo,vbmeta,vbmeta_system,recovery,system,system_ext,product,vendor}.img` of one build, containing the APEX, the property and the list; the rollback copies in `~/aosp/tab/rollback-20261130/`.

- [ ] **Step 1: Write `test-ffmpeg-image.sh [OUT]`** (OUT defaults to `~/aosp/out/target/product/J606L`). One `ok`/`FAIL` line per check, exit code = number of failures:
  - `vendor/apex/com.android.hardware.media.c2.ffmpeg.apex` or `.capex` exists;
  - `vendor/build.prop` has the exact line `media.c2.hal.selection=aidl`;
  - `product/etc/media_codecs_c2.xml` parses (`python3 -I`), and the set of `MediaCodec` names is exactly `{c2.ffmpeg.mpeg4.decoder, c2.ffmpeg.mpeg2.decoder, c2.ffmpeg.ac3.decoder, c2.ffmpeg.alac.decoder, c2.ffmpeg.mp2.decoder}`, each with `<Attribute name="software-codec"/>`;
  - `vendor/etc/media_codecs_c2.xml` does not exist;
  - `avbtool verify_image --image vbmeta.img --follow_chain_partitions` (from `~/aosp/out/host/linux-x86/bin`, run in OUT) exits 0: every image belongs to this vbmeta.

- [ ] **Step 2: Run it on the current output**

Run: `bash ~/aosp/logs/tab-ffmpeg-2026-11-30/tests/test-ffmpeg-image.sh`
Expected: FAIL on the APEX, the property and the list (3 failures); the vbmeta check ok.

- [ ] **Step 3: Save the way back.** `command cp -f` the nine images listed under Interfaces to `~/aosp/tab/rollback-20261130/` with a `SHA256SUMS`. Expected: nine files, checksums equal to the originals.

- [ ] **Step 4: Write the codec list and the makefile lines**
  - `media_codecs_ffmpeg_c2.xml`: a `<MediaCodecs><Decoders>` with the five entries, copied from the family's `media_codecs_ffmpeg_c2.xml` (alias, `software-codec`, limits); `c2.ffmpeg.mpeg2.decoder` gets `software-codec` and `size` max `1920x1088`. A header comment says why only these five (Qualcomm's hardware for H.264/HEVC/VP9, Android's own for the rest; a component is listed only when its store and this file both name it).
  - `device.mk`, in `# Media`: `PRODUCT_PACKAGES += com.android.hardware.media.c2.ffmpeg`; `PRODUCT_COPY_FILES += $(LOCAL_PATH)/configs/media/media_codecs_ffmpeg_c2.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/media_codecs_c2.xml`; `PRODUCT_VENDOR_PROPERTIES += media.c2.hal.selection=aidl`. Comments: the HIDL/AIDL selection (`HalSelection.cpp`, `ro.vendor.api_level` 29), why `/product` (the family module owns `vendor/etc/media_codecs_c2.xml`).

- [ ] **Step 5: Build.** `command free -g` (≥ 50 GB available), then the build of the Global Constraints; wait with `docker wait aosp-build` in the background.
Expected: `exit=0`; the log's last lines name the images.

- [ ] **Step 6: Run the image test**

Run: `bash ~/aosp/logs/tab-ffmpeg-2026-11-30/tests/test-ffmpeg-image.sh`
Expected: all ok, exit 0.

- [ ] **Step 7: Commit** `device/lenovo/J606L/device.mk` and the XML: "Tablet: FFmpeg codec service for Xvid, MPEG-2, AC-3, ALAC and MP2".

### Task 2: On the tablet

**Files:**
- Create: `tests/CodecProbe.java` (copy of `~/aosp/logs/hwdec-2026-11-20/tools/CodecProbe.java` plus two modes), `tests/codecprobe.dex`, `tests/make-clips.sh`, `tests/test-ffmpeg-tablet.sh`, `tests/test-ffmpeg-decode.sh`, `tests/flash-slot-a.sh`
- Modify (only if a refusal appears): `device/lenovo/J606L/sepolicy/vendor/*.te`

**Interfaces:**
- Consumes: Task 1's images.
- Produces: `CodecProbe all` (one line per codec of `MediaCodecList.ALL_CODECS`: `name type encoder|decoder`, in list order) and `CodecProbe encode NAME` (encodes 60 synthetic 640x480 frames, YUV420 flexible, `video/avc`, prints `encoder=NAME frames=N bytes=M`; NAME `first` = the first `video/avc` encoder of the list).

- [ ] **Step 1: Tools.** Add the two modes to `CodecProbe.java`; build the dex with `javac --release 17 -cp $AOSP_SRC/prebuilts/sdk/current/public/android.jar` and `d8` (`~/aosp/out/host/linux-x86/bin`). `make-clips.sh DIR` makes, with the PC's ffmpeg from `testsrc2` and a 48-row band of ten bars carrying the frame number (bar k white = bit k, as `CodecProbe.code` reads it): `xvid-bf.mkv` (mpeg4, Advanced Simple, `-bf 2`, `-vtag XVID`, 640x352, 24/s, 10 s), `mpeg2.ts` (MPEG-2, 720x576, 25/s, 5 s), `h264.mp4`, `vp8.webm`, and raw `tone.ac3`, `tone.mp2`, `tone.mp3` with piece lists of whole frames (`size timestamp_us` per line, from `ffprobe -show_packets`).

- [ ] **Step 2: Write `test-ffmpeg-tablet.sh BASELINE`** (reads only; serial from `TAB_SERIAL` or the one J606L on adb; `exec < /dev/null`): `getprop media.c2.hal.selection` is `aidl`; `service check android.hardware.media.c2.IComponentStore/default` says found; a process `android.hardware.media.c2-service-ffmpeg` runs; `CodecProbe all` minus BASELINE is exactly the five `c2.ffmpeg.*` names and BASELINE minus it is empty; the first `video/avc`, `video/hevc` and `video/x-vnd.on2.vp9` decoders start with `OMX.qcom.`; the first `video/mp4v-es` decoder is `c2.ffmpeg.mpeg4.decoder`; `logcat -b crash -d` has no `c2-service-ffmpeg`; `logcat -d` has no `avc:  denied` with `scontext=u:r:mediacodec`.

- [ ] **Step 3: Write `test-ffmpeg-decode.sh CLIPS`**: pushes the clips and the dex to `/data/local/tmp/ffmpegtest/`, runs as shell and checks:
  - `CodecProbe order xvid-bf.mkv c2.ffmpeg.mpeg4.decoder` and the same with `41667` (AVI-style timestamps): 0 frames out of order;
  - `CodecProbe decode mpeg2.ts` picks `c2.ffmpeg.mpeg2.decoder` and decodes all frames;
  - `CodecProbe audio` of `tone.ac3` with `c2.ffmpeg.ac3.decoder`, of `tone.mp2` with `c2.ffmpeg.mp2.decoder`, of `tone.mp3` with `c2.android.mp3.decoder`: samples > 0, no jump beyond 1 ms;
  - `CodecProbe decode h264.mp4` picks an `OMX.qcom.` decoder; `decode h264.mp4 c2.android.avc.decoder` and `decode vp8.webm` (picks `c2.android.vp8.decoder`) decode all frames;
  - `CodecProbe encode first` and `encode c2.android.avc.encoder`: frames 60, bytes > 0;
  then removes `/data/local/tmp/ffmpegtest`.

- [ ] **Step 4: Record the baseline and run both tests before writing**

Run: `CodecProbe all` into `baseline-codecs.txt`; then both tests.
Expected: `test-ffmpeg-tablet.sh` FAIL (property `hidl`/empty, no service, five names missing); `test-ffmpeg-decode.sh` FAIL on the three `c2.ffmpeg` decoders and on the Xvid order; ok on H.264, VP8, MP3 and both encoders (the baseline of what must keep working).

- [ ] **Step 5: Write `flash-slot-a.sh LOG`** (after the battery check; `adb reboot fastboot`, wait for `SERIAL fastbootd`, `getvar current-slot` must be `a`; `fastboot flash NAME_a IMAGE` for boot, dtbo, vbmeta, vbmeta_system, recovery, system, system_ext, product, vendor, each with the image's sha256 prefix in the log; `fastboot reboot`), then run it. All slot-a images go from one build, because the tablet's system, system_ext and product are older than the output's (`ro.*.build.date.utc` 1796040809 against 1796043016) and vbmeta must match every partition.
Expected: nine `Finished` lines; `sys.boot_completed` 1 within 3 minutes.

- [ ] **Step 6: Run both tests after writing**

Run: `test-ffmpeg-tablet.sh baseline-codecs.txt`, then `test-ffmpeg-decode.sh CLIPS`.
Expected: all ok. A refusal or a blocked system call: find its cause, add the rule (with its reason) or the seccomp line, rebuild, write the changed images, and run both tests again; each such change is a `Ruling:` in the ledger.

- [ ] **Step 7: Commit** any SELinux or seccomp change (`tests/` stays outside git).

### Task 3: The user's checks and the documents

**Files:**
- Modify: `docs/lenovo-tab-p11-lte.md` (faults table, hardware table, a section "Video and sound formats"), `README.md` (tablet status row), `CLAUDE.md` (tablet section: one bullet)

- [ ] **Step 1: Ask the user** to play the film in VLC with hardware acceleration on Automatic (with a seek), open it in Gallery, and play a YouTube video. Read afterwards, without driving the tablet: VLC's decoder name and the count of `picture is too late` lines in logcat, and the Gallery's decoders from `dumpsys media.metrics` (`c2.ffmpeg.mpeg4.decoder`, `c2.ffmpeg.ac3.decoder`).
Expected: the user's word that the film is smooth in both and YouTube plays; VLC on `c2.ffmpeg.mpeg4.decoder` with few or no late pictures.

- [ ] **Step 2: Documents.** The guide: what changed, why AIDL, the five formats, the tests and where their logs are, the rollback copies. README: the tablet's media row. CLAUDE.md: one bullet in the tablet section (the selection property, the five-name list in `/product`, the tests' path, the user's results).

- [ ] **Step 3: Commit** the three documents together with the earlier uncommitted app results (YouTube, Firefox, Aurora Store rows).
