#!/usr/bin/env bash
# Final review fix pass (2026-11-30): device/arm64_tablet/J606L/amplifier/audio_amplifier.c, compiled on
# the PC against stand-ins (amp-test/stub) and driven as the audio HAL drives it. The speaker
# feedback must keep running after a successful start, a failed start must leave nothing behind,
# the device must have a close function (adev_close calls it), and the speakers' arrangement
# must be sent again whenever the speakers start (2026-12-01).
src="${1:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)/device/arm64_tablet/J606L/amplifier/audio_amplifier.c}"
here="$(cd "$(dirname "$0")" && pwd)"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
cases="$(grep -o -E 'case SND_DEVICE_OUT_[A-Z_]+' "$src" | awk '{print $2}' | sort -u | tr '\n' ',')"
[[ -n "$cases" ]] || { echo "FAIL no speaker devices found in $src"; exit 1; }
cp "$src" "$w/audio_amplifier.c"
gcc -std=gnu11 -Wall -Wno-unused-function -I"$here/amp-test/stub" -I"$w" "-DSND_CASES=$cases" \
    -o "$w/test_amp" "$here/amp-test/test_amp.c" > "$w/cc.log" 2>&1 || { echo "FAIL compile:"; cat "$w/cc.log"; exit 1; }
[[ -s "$w/cc.log" ]] && { echo "compiler warnings:"; cat "$w/cc.log"; }
"$w/test_amp"; fails=$?

# The feedback's PCM and route, as the HAL reads them for this card (bengal-idp-snd-card is an
# internal-codec card: audio_platform_info_intcodec.xml). Lenovo's HAL had PCM 39 compiled in for
# USECASE_AUDIO_SPKR_CALIB_TX; ours defaults to 25, so the platform file must say 39, the
# kernel's "Primary TDM0 TX_Hostless" (hw:x,39, fed by PRI_TDM_TX_0).
dev="$(dirname "$(dirname "$src")")"
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
k="${KERNEL_AUDIO:-$AOSP_SRC/kernel/lenovo/sm6115/techpack/audio/asoc}"
xml="$dev/configs/audio/audio_platform_info_intcodec.xml"
ids="$(sed -n '/<pcm_ids>/,/<\/pcm_ids>/p' "$xml" | grep -c '<usecase name="USECASE_AUDIO_SPKR_CALIB_TX" type="in" id="39" */>')"
[[ "$ids" == 1 ]] || { echo "FAIL $xml: USECASE_AUDIO_SPKR_CALIB_TX type in id 39 listed $ids time(s) in <pcm_ids>, want 1"; fails=$((fails+1)); }
other="$(sed -n '/<pcm_ids>/,/<\/pcm_ids>/p' "$xml" | grep 'type="in" id="39"' | grep -v USECASE_AUDIO_SPKR_CALIB_TX)"
[[ -z "$other" ]] || { echo "FAIL $xml: another capture usecase on PCM 39: $other"; fails=$((fails+1)); }
grep -q 'audio_platform_info_intcodec.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio_platform_info_intcodec.xml' "$dev/device.mk" \
    || { echo "FAIL $dev/device.mk does not install configs/audio/audio_platform_info_intcodec.xml"; fails=$((fails+1)); }
route="$(sed -n '/<path name="spkr-vi-record">/,/<\/path>/p' "$dev/configs/audio/mixer_paths_bengal_idp.xml")"
grep -q '<ctl name="PRI_TDM_RX_VI_FB_MUX" value="PRI_TDM_TX_0" */>' <<<"$route" \
    || { echo "FAIL mixer_paths_bengal_idp.xml: no spkr-vi-record path that routes PRI_TDM_TX_0 to the VI feedback"; fails=$((fails+1)); }
if [[ -f "$k/bengal.c" ]]; then
    link="$(grep -A3 -F '{/* hw:x,39 */' "$k/bengal.c" | tr -d '\t')"
    grep -q '.cpu_dai_name = "PRI_TDM_TX_0_HOSTLESS"' <<<"$link" && grep -q '.stream_name = "Primary TDM0 Hostless Capture"' <<<"$link" \
        || { echo "FAIL $k/bengal.c: hw:x,39 is not the primary TDM0 hostless capture"; fails=$((fails+1)); }
else echo "note: no kernel source at $k; link 39 not checked"; fi
echo "failures (with the configuration): $fails"
exit "$fails"
