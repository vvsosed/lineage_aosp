# Tablet: FFmpeg codec service (design)

2026-11-30. Lenovo Tab P11 LTE, `lineage_J606L` (arm64, SM6115). Short design: a small change.

## Why

The user's Xvid film (MPEG-4 Part 2, Advanced Simple, B-frames; AC-3 5.1 in AVI) played slowly
and jerkily in VLC. With VLC's default (hardware acceleration "Automatic") VLC hands the video to
MediaCodec, Android picks `c2.android.mpeg4.decoder`, and that decoder has no B-frames: it
decodes the first picture of each packed packet and drops the B-frame ("decoded frame, ignoring
further trailing bytes", 1,687 times in two minutes), so most pictures come late or not at all.
The processor was 87% idle. The tablet's Qualcomm decoders cover H.264, HEVC and VP9 only. The
notebook solved the same film with LineageOS's FFmpeg codec service; the user asked for the same
here ("ok, lets add FFmpeg codec service").

## Goals

- Xvid/DivX (MPEG-4 Part 2) with B-frames decoded correctly through MediaCodec: VLC with its
  default setting, the Gallery (Glimpse, Media3) and any other MediaCodec player.
- The sound formats Android has no decoder for, as on the notebook: AC-3, ALAC, MPEG audio layer
  II (Gallery plays the film with sound).
- MPEG-2 video (DVD rips, TV recordings), for which the tablet has no decoder at all.

## Non-goals

- H.264, HEVC, VP9: stay with Qualcomm's hardware decoders (`OMX.qcom.*`). VP8, AV1, H.263, AAC,
  MP3, FLAC, Vorbis, Opus: stay with Android's own decoders.
- Decoding on the GPU (Adreno has no VA-API; FFmpeg decodes these five on the processor, with
  NEON and threads).
- Raw `.ac3` files (no Android extractor reads them; unchanged from the notebook).
- Any change to the notebook's or the VM's builds.

## Anti-goals

- A format that works today moving to the processor (YouTube's VP9, a camera's H.264) or stopping.
- A tablet with an empty codec list (the notebook's first install of 2026-11-20: a store that
  crashed while listing took Android's own decoders with it).
- A tablet stuck in a state that only root can undo: the build's own boot image has no root.

## Approaches

- **A, chosen by the user ("Lets do A"): switch the tablet's Codec2 interface to AIDL.** The
  vendor partition is from Android 10 (`ro.vendor.api_level` 29), so Android 17's
  `IsCodec2AidlHalSelected()` (`frameworks/av/media/codec2/hal/common/HalSelection.cpp`) talks
  HIDL to codec stores unless `media.c2.hal.selection` is `aidl`; the `aidl_hal` flag is on in
  this release. LineageOS's FFmpeg service is AIDL-only. One vendor property switches the tablet;
  Android's software store already runs as AIDL there (`IComponentStore/software` in
  `service list`, next to its HIDL twin). Cost: every Codec2 software decode and encode then goes
  the AIDL way, which this tablet has not run. OMX (`OMX.qcom.*`) is unaffected; Codec2 input
  surfaces stay HIDL-style (`debug.stagefright.c2inputsurface` unset).
- B: an HIDL front end for the FFmpeg service. Leaves the rest untouched, but adds a service main
  and manifest that nothing else runs or has tested. Not chosen.
- C, offered earlier: hide Android's MPEG-4 decoder so VLC falls back to its own. Costs Gallery
  its Xvid entirely. Not chosen.

## Design

1. `device/lenovo/J606L/device.mk`: `PRODUCT_PACKAGES += com.android.hardware.media.c2.ffmpeg`
   (the vendor APEX of `external/ffmpeg_codec2`, as on the notebook) and
   `PRODUCT_VENDOR_PROPERTIES += media.c2.hal.selection=aidl` (`codec2_config_prop`, a
   `system_vendor_config_prop`: vendor may set it). Each with its reason in a comment.
2. The codec list: the tablet's own file in `device/lenovo/J606L/configs/media/`, installed as
   `/product/etc/media_codecs_c2.xml`. It names `c2.ffmpeg.mpeg4.decoder`,
   `c2.ffmpeg.mpeg2.decoder`, `c2.ffmpeg.ac3.decoder`, `c2.ffmpeg.alac.decoder` and
   `c2.ffmpeg.mp2.decoder`, each with `software-codec`. A Codec2 component is listed only when
   both its store and this file name it, so the store's H.264, HEVC, VP8, VP9, AV1, H.263, AAC,
   MP3, FLAC and Vorbis components stay unlisted. Why `/product`: the family's module
   `media_codecs_ffmpeg_c2.xml` (`device/mainline/common/optional/media-c2-hal_ffmpeg`) owns the
   install path `vendor/etc/media_codecs_c2.xml` for every product, and two modules installing
   one path stop Kati; Codec2InfoBuilder searches `/product/etc` first.
3. No change to `external/ffmpeg_codec2` or `external/ffmpeg` is expected: the tree's patches
   gate VA-API to x86_64, FFmpeg's top-level configuration is LineageOS's own aarch64 one (NEON,
   no hardware acceleration), and the store's ranking (0x110) puts the five ahead of Android's
   (0x200). The notebook's fixes of `0002` (AVI timestamps, AC-3 in pieces, MPEG-4 profiles)
   apply unchanged.
4. SELinux: AOSP's `mediacodec` policy already serves `hal_codec2` and labels
   `IComponentStore/default`; the APEX labels its binary `mediacodec_exec`. A refusal found on
   the tablet gets a rule (or a `dontaudit` where AOSP's neverallows forbid it) in
   `device/lenovo/J606L/sepolicy` with its reason.

## Constraints

- Build with `BUILD_JOBS=8` after `command free -g` (a changed package list repeats the Soong
  analysis, ~48 GB peak for this product).
- Write `vendor_a` and `product_a` and restart under the standing permission; battery first
  (Android 50 %, bootloader 3,800 mV); the serial masked in every log.
- Before the build overwrites them, copy the current `vendor.img` and `product.img` of
  `out/target/product/J606L` to `~/aosp/tab/` as the way back (the tablet has no root to unset
  the property).
- The user's files are read only and their names never printed; the tablet is not driven while
  the user uses it.

## Done means

- Android's codec list is the old one plus exactly the five `c2.ffmpeg.*` components; `OMX.qcom.*`
  still first for H.264, HEVC and VP9; the service runs in `mediacodec` with no SELinux refusal
  and no crash.
- Android's software codecs still work through the AIDL store: an AAC and an H.264 decode with
  `c2.android.*`, and an encode (`screenrecord --codec-name c2.android.avc.encoder`).
- An Xvid clip with B-frames decodes with no picture out of order (`CodecProbe order`), and a
  Gallery playback of an Xvid AVI with AC-3 starts both decoders.
- The user's film plays smoothly in VLC with hardware acceleration on Automatic, and YouTube still
  plays (the user's word for both).

## Left to the builder

The exact limits in the codec list (start from the notebook's entries), the test clips and
scripts, and where the logs go (`~/aosp/logs/tab-ffmpeg-2026-11-30/`).
