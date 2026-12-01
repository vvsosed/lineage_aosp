#!/usr/bin/env bash
# The accelerometer as Android passes it on (dumpsys sensorservice: the last events of the
# non-wakeup accelerometer; the system's face-down detector keeps it running while the screen is
# on), with the tablet held still and upright by hand (reads only):
#   test-car-posture.sh landscape   the car interface upright: gravity on +y
#   test-car-posture.sh portrait    turned a quarter turn either way: gravity on x, either sign
# Exit code = failures.
set -uo pipefail
exec < /dev/null
pose="${1:?usage: test-car-posture.sh landscape|portrait}"
S="${TAB_SERIAL:-}"
if [[ -z "$S" ]]; then
    for s in $(adb devices | awk 'NR > 1 && $2 == "device" { print $1 }'); do
        [[ "$(adb -s "$s" shell getprop ro.product.device | tr -d '\r')" == J606L ]] && S="$s"
    done
fi
[[ -n "$S" ]] || { echo "no J606L on adb"; exit 100; }
now="$(adb -s "$S" shell date +%H:%M:%S | tr -d '\r')"
read -r n x y z last < <(adb -s "$S" shell dumpsys sensorservice | tr -d '\r' | awk '
    /Accelerometer Non-wakeup: last/ { p = 1; next }
    p && /^\t/ { if (match($0, /wall=[0-9:.]+/)) w = substr($0, RSTART + 5, 8)
                 sub(/^.*\) /, ""); gsub(/,/, ""); n++; if (n > 30) next; x += $1; y += $2; z += $3; next }
    p { exit }
    END { if (n > 30) n = 30; if (n) printf "%d %.2f %.2f %.2f %s\n", n, x / n, y / n, z / n, w; else print "0 0 0 0 none" }')
echo "INFO  $n events, mean x=$x y=$y z=$z, newest at $last (device time $now)"
(( n > 0 )) || { echo "FAIL  no accelerometer events"; exit 1; }
case "$pose" in
    landscape) awk -v x="$x" -v y="$y" 'BEGIN { exit !(y > 7 && x < 3 && x > -3) }' \
                   && { echo "ok    landscape: gravity on +y"; exit 0; } \
                   || { echo "FAIL  landscape: gravity not on +y"; exit 1; } ;;
    portrait)  awk -v x="$x" -v y="$y" 'BEGIN { exit !((x > 7 || x < -7) && y < 3 && y > -3) }' \
                   && { echo "ok    portrait: gravity on x"; exit 0; } \
                   || { echo "FAIL  portrait: gravity not on x"; exit 1; } ;;
    *) echo "usage: test-car-posture.sh landscape|portrait"; exit 2 ;;
esac
