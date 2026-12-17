#!/usr/bin/env bash
# Checks the tablet's build output for the FFmpeg codec service (plan 2026-11-30-tablet-ffmpeg-codecs,
# Task 1). Reads only. One ok/FAIL line per check; the exit code is the number of failures.
#   test-ffmpeg-image.sh [OUT]      OUT: $AOSP_OUT/target/product/J606L
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
OUT="${1:-$AOSP_OUT/target/product/J606L}"
AVBTOOL="${AVBTOOL:-$AOSP_OUT/host/linux-x86/bin/avbtool}"
fail=0
check() { if [[ "$1" == 0 ]]; then echo "ok    $2"; else echo "FAIL  $2${3:+: $3}"; fail=$((fail + 1)); fi; }

# Either name will do (compressed or not); `ls` of both fails when one is absent.
apex=1; for e in apex capex; do [[ -f "$OUT/vendor/apex/com.android.hardware.media.c2.ffmpeg.$e" ]] && apex=0; done
check $apex "the APEX com.android.hardware.media.c2.ffmpeg in vendor/apex"

prop=1; grep -q -x 'media.c2.hal.selection=aidl' "$OUT/vendor/build.prop" 2>/dev/null && prop=0
check $prop "vendor/build.prop: media.c2.hal.selection=aidl" \
    "$(grep -h '^media.c2.hal.selection' "$OUT/vendor/build.prop" 2>/dev/null || echo 'no such line')"

msg="$(python3 -I - "$OUT/product/etc/media_codecs_c2.xml" <<'EOF' 2>&1
import sys, xml.etree.ElementTree as ET
want = {"c2.ffmpeg.mpeg4.decoder", "c2.ffmpeg.mpeg2.decoder", "c2.ffmpeg.ac3.decoder",
        "c2.ffmpeg.alac.decoder", "c2.ffmpeg.mp2.decoder"}
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception as e:
    sys.exit(f"does not parse ({type(e).__name__})")
codecs = root.findall("./Decoders/MediaCodec") + root.findall("./Encoders/MediaCodec")
names = {c.get("name") for c in codecs}
if names != want:
    sys.exit(f"names {sorted(names)}; missing {sorted(want - names)}, extra {sorted(names - want)}")
soft = [c.get("name") for c in codecs
        if not any(a.get("name") == "software-codec" for a in c.findall("Attribute"))]
if soft:
    sys.exit(f"without software-codec: {soft}")
EOF
)"
check $? "product/etc/media_codecs_c2.xml names exactly the five, each software-codec" "$msg"

nov=0; [[ -e "$OUT/vendor/etc/media_codecs_c2.xml" ]] && nov=1
check $nov "no vendor/etc/media_codecs_c2.xml"

avb="$(cd "$OUT" && "$AVBTOOL" verify_image --image vbmeta.img --follow_chain_partitions 2>&1)"
check $? "avbtool: every image belongs to vbmeta.img" "$(tail -n 1 <<<"$avb")"

exit "$fail"
