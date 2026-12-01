#!/usr/bin/env bash
# The tablet's state with the FFmpeg codec service (plan 2026-11-30-tablet-ffmpeg-codecs, Task 2).
# Reads only (the probe goes to /data/local/tmp/ffmpegprobe and is removed).
#   test-ffmpeg-tablet.sh BASELINE    BASELINE: `CodecProbe all` from before the change
# One ok/FAIL line per check; the exit code is the number of failures. Serial: TAB_SERIAL or the
# one J606L on adb.
set -uo pipefail
exec < /dev/null   # adb hands its standard input to the device
B="${1:?usage: test-ffmpeg-tablet.sh BASELINE}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="${TAB_SERIAL:-}"
if [[ -z "$S" ]]; then
    for s in $(adb devices | awk 'NR > 1 && $2 == "device" { print $1 }'); do
        [[ "$(adb -s "$s" shell getprop ro.product.device </dev/null | tr -d '\r')" == J606L ]] && S="$s"
    done
fi
[[ -n "$S" ]] || { echo "no J606L on adb"; exit 100; }
sh() { adb -s "$S" shell "$@" 2>&1 | tr -d '\r'; }
fail=0
ok()  { echo "ok    $*"; }
bad() { echo "FAIL  $*" | sed "s/$S/SERIAL/g"; fail=$((fail + 1)); }

v="$(sh getprop media.c2.hal.selection)"
[[ "$v" == aidl ]] && ok "media.c2.hal.selection=aidl" || bad "media.c2.hal.selection='$v'"

v="$(sh service check android.hardware.media.c2.IComponentStore/default)"
[[ "$v" == *": found"* ]] && ok "IComponentStore/default registered" || bad "IComponentStore/default: $v"

v="$(sh ps -A -o PID,ARGS | grep -E 'c2-service-ffmp[e]g' | awk '{print $1}')"
[[ -n "$v" ]] && ok "the service runs (pid $v)" || bad "no process android.hardware.media.c2-service-ffmpeg"

T=/data/local/tmp/ffmpegprobe
adb -s "$S" push "$here/codecprobe.dex" "$T/codecprobe.dex" >/dev/null 2>&1
now="$(mktemp)"
sh "CLASSPATH=$T/codecprobe.dex app_process $T CodecProbe all" > "$now"
sh rm -rf "$T" >/dev/null
r="$(python3 -I - "$B" "$now" <<'EOF'
import sys
base = [l.split() for l in open(sys.argv[1]) if l.strip()]
now = [l.split() for l in open(sys.argv[2]) if l.strip()]
five = {"c2.ffmpeg.mpeg4.decoder", "c2.ffmpeg.mpeg2.decoder", "c2.ffmpeg.ac3.decoder",
        "c2.ffmpeg.alac.decoder", "c2.ffmpeg.mp2.decoder"}
aliases = {n.replace("c2.ffmpeg.", "OMX.ffmpeg.") for n in five}
bn, nn = {l[0] for l in base}, {l[0] for l in now}
new, gone = nn - bn, bn - nn
err = []
if gone: err.append("gone: %s" % sorted(gone))
if not five <= new: err.append("missing: %s" % sorted(five - new))
if new - five - aliases: err.append("unexpected: %s" % sorted(new - five - aliases))
print("; ".join(err) if err else "%d codecs before, %d now; new: %s" % (len(bn), len(nn), sorted(new)))
def first(t):
    return next((l[0] for l in now if len(l) == 3 and l[1] == t and l[2] == "decoder"), "none")
for t, want in (("video/avc", "OMX.qcom."), ("video/hevc", "OMX.qcom."),
                ("video/x-vnd.on2.vp9", "OMX.qcom."), ("video/mp4v-es", "c2.ffmpeg.mpeg4.decoder")):
    print("FIRST %s %s %s" % (t, first(t), "ok" if first(t).startswith(want) else "want " + want))
sys.exit(1 if err else 0)
EOF
)"
rc=$?
rm -f "$now"
list="$(grep -v '^FIRST' <<<"$r")"
(( rc == 0 )) && ok "codec list: $list" || bad "codec list: $list"
while read -r _ t n verdict; do
    [[ "$verdict" == ok ]] && ok "first $t decoder: $n" || bad "first $t decoder: $n ($verdict)"
done < <(grep '^FIRST' <<<"$r")

v="$(sh logcat -b crash -d | grep -c 'c2-service-ffmpeg')"
(( v == 0 )) && ok "no crash of the service in the crash log" || bad "$v crash lines of the service"

# adbd logs every shell command it runs, a search for a refusal included: leave its lines out,
# and use a pattern whose own text does not match it ("denied +\{" is not "denied  {").
refusals() { sh logcat -d | grep -v 'adbd service requested' | grep -E 'avc: +denied +\{' | grep 'scontext=u:r:mediacodec'; }
v="$(refusals | grep -c .)"
(( v == 0 )) && ok "no SELinux refusal for mediacodec in logcat" || bad "$v refusals for mediacodec: $(refusals | head -2)"

exit "$fail"
