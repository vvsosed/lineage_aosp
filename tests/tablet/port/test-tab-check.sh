#!/usr/bin/env bash
# Task 6 (rewritten in the final fix pass, 2026-11-30): tab-check.sh against a stand-in adb with
# canned answers of a healthy and of a broken tablet, each as SELinux lets the shell read it:
# FAKE_READ=yes (permissive: /proc/asound, the battery's sysfs, /data/tombstones readable) and
# FAKE_READ=no (enforcing: all three refused). LineageOS has no su: `command -v su` is empty.
# The stand-in logs any command it was not given an answer for.
set -u
script="${1:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)/scripts/tab-check.sh}"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
mkdir -p "$w/bin"
cat > "$w/bin/adb" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == devices ]]; then echo "List of devices attached"; printf 'nb\tdevice\ntab1\tdevice\n'; exit 0; fi
[[ "$1" == -s ]] && { s="$2"; shift 2; }
shift   # shell
# Like adb, the stand-in passes its standard input on to the remote command, which reads all of it
# (final review, 2026-11-30: a loop over `adb devices` lost its next lines that way).
cat > /dev/null
bad() { [[ "$FAKE_STATE" == bad ]]; }
rd() { [[ "$FAKE_READ" == yes ]]; }
case "$*" in
    "getprop ro.product.device") [[ "$s" == nb ]] && echo tm1709_car || echo J606L ;;
    "getprop sys.boot_completed") echo 1 ;;
    "getprop ro.crypto.state") bad && echo unencrypted || echo encrypted ;;
    "getprop ro.crypto.type") echo file ;;
    "command -v su") ;;
    "dumpsys SurfaceFlinger") echo "foo"; bad && echo "GLES: Google, llvmpipe" || echo "GLES: Qualcomm, Adreno (TM) 610, OpenGL ES 3.2 V@0502.0" ;;
    "dumpsys input") echo "  3: himax-touchscreen"; echo "      Sources: TOUCHSCREEN | STYLUS" ;;
    "cmd wifi status") bad && echo "Wifi is disabled" || echo "Wifi is connected to \"home\"" ;;
    "cat /proc/asound/cards >/dev/null 2>&1 && echo yes") rd && echo yes ;;
    "cat /proc/asound/cards") rd && ! bad && echo " 0 [bengalidpsndc ]: bengal-idp-snd- - bengal-idp-snd-card" ;;
    "dumpsys media.audio_flinger") echo "Output thread 0x7a (MIXER):"; echo "Output thread 0x7b (OFFLOAD):" ;;
    "pidof android.hardware.audio.service") bad || echo 912 ;;
    # a broken tablet runs a stand-in health service: a made-up level, no voltage
    "dumpsys battery") echo "  present: true"; bad && echo "  level: 85" || echo "  level: 77"; bad && echo "  voltage: 0" || echo "  voltage: 4012" ;;
    "pidof android.hardware.health-service.qti") bad || echo 700 ;;
    "cat /sys/class/power_supply/battery/capacity >/dev/null 2>&1 && echo yes") rd && echo yes ;;
    "cat /sys/class/power_supply/battery/capacity") rd && echo 77 ;;
    "dumpsys media.camera") bad && echo "Number of camera devices: 0" || echo "Number of camera devices: 2" ;;
    getenforce) bad && echo Permissive || echo Enforcing ;;
    "logcat -b events -d")
        echo "11-29 12:00:00.000  1000  1234 I am_crash: [0,4321,com.android.phone,-1,java.lang.X,boom,X.java,1,0]"
        bad && echo "11-29 12:00:10.000  1000  1234 I am_crash: [0,4322,com.android.phone,-1,java.lang.X,boom,X.java,1,0]"
        bad && echo "11-29 12:00:20.000  1000  1234 I am_anr: [0,555,com.android.systemui,0,timeout]" ;;
    "logcat -b crash -d") bad && echo "11-29 12:00:30.000  2222  2222 F libc    : Fatal signal 11 (SIGSEGV), code 1" ;;
    'ls /data/tombstones; echo rc=$?')
        if rd; then bad && echo tombstone_00; echo rc=0
        else echo "ls: /data/tombstones: Permission denied"; echo rc=1; fi ;;
    *) echo "unexpected: $*" >> "$FAKE_LOG" ;;
esac
EOF
chmod +x "$w/bin/adb"
fails=0
for read in yes no; do
    out="$(env PATH="$w/bin:$PATH" FAKE_LOG="$w/log" FAKE_STATE=good FAKE_READ=$read "$script" 2>&1 < /dev/null)"; rc=$?
    echo "$out" | sed "s/^/  good, readable=$read: /"
    [[ $rc == 0 && "$(grep -c '^ok ' <<<"$out")" == 11 ]] || { echo "FAIL good tablet (readable=$read): exit $rc"; fails=$((fails+1)); }
    out="$(env PATH="$w/bin:$PATH" FAKE_LOG="$w/log" FAKE_STATE=bad FAKE_READ=$read "$script" 2>&1 < /dev/null)"; rc=$?
    echo "$out" | sed "s/^/  bad, readable=$read:  /"
    for c in encryption gpu wifi sound battery camera selinux crashes; do
        grep -q "^PROBLEM $c " <<<"$out" || { echo "FAIL bad tablet (readable=$read): no PROBLEM for $c"; fails=$((fails+1)); }
    done
    [[ $rc == 8 ]] || { echo "FAIL bad tablet (readable=$read): exit $rc, want 8"; fails=$((fails+1)); }
    grep -q tab1 <<<"$out" && { echo "FAIL the serial is printed"; fails=$((fails+1)); }
done
[[ -s "$w/log" ]] && { echo "FAIL unexpected commands:"; sort -u "$w/log"; fails=$((fails+1)); }
echo "failures: $fails"
exit "$fails"
