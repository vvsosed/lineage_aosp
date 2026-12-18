#!/usr/bin/env bash
# The service behind the home screen's debug panel (device/x86_64_pc/tm1709_car/debugpanel),
# compiled for this PC: its answers, and what it refuses. logcat, dumpsys and pm are stand-ins.
#   tests/notebook/debugpanel/test-helper.sh   (exit code = failures)
set -u
repo="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
fails=0; fail() { echo "FAIL $*"; fails=$((fails + 1)); }
mkdir "$w/bin"
g++ -std=c++17 -Wall -Wextra -Werror "-DTOOLS=\"$w/bin/\"" -o "$w/helper" \
    "$repo/device/x86_64_pc/tm1709_car/debugpanel/debugpanel.cpp" || { echo "does not compile"; exit 1; }
for t in dumpsys pm; do printf '#!/bin/sh\necho "%s $*" | tee -a "%s/calls"\n' "$t" "$w" > "$w/bin/$t"; done
cat > "$w/bin/logcat" <<EOF2
#!/bin/sh
echo "logcat \$*" >> "$w/calls"
cat <<'LOG'
--------- beginning of main
12-17 14:32:07.123 1010123  4321  4330 E Player  : no source
12-17 14:32:07.200  1000   749   780 I ActivityManager: Process com.example.app (pid 4321) has died
12-17 14:32:07.300 1010124  5555  5555 W Other   : uid 1010123 is not mine
12-17 14:32:07.400  1000   749   780 I ActivityManager: Start proc 9:com.example.app2/u10a124
12-17 14:32:07.500  1000   749   780 I ActivityManager: Start proc 9:com.example.app.more/u10a125
12-17 14:32:07.600  1000   749   780 I ActivityManager: Start proc 9:org.com.example.app/u10a126
12-17 14:32:07.700  1000   749   780 I ActivityTaskManager: Displayed com.example.app/.Main
12-17 14:32:07.800  1000   749   780 E ActivityManager: ANR in com.example.app.
12-17 14:32:07.850  1000   749   780 V RotaryController: PackageName: com.example.app; Action: 0
12-17 14:32:07.860 1010123  4321  4330 V Player  : buffer
12-17 14:32:07.900  1000   749   780 W ActivityManager: Timeout of com.example.app.PlayService
LOG
exec sleep 30
EOF2
chmod +x "$w/bin/"*
ask() { printf '%s\n' "$@" | timeout 5 "$w/helper" --stdin; }
# The log runs until the other side closes: keep the input open for a second.
asklog() { { printf '%s\n' "$1"; sleep 1; } | timeout 5 "$w/helper" --stdin; }

# stat: this shell's own user, against /proc
out="$(ask "stat $(id -u)")"
[[ "$out" =~ ^procs=([0-9]+)\ pid=([0-9]+)\ pss_kb=([0-9]+)\ ticks=([0-9]+)\ total=([0-9]+)$ ]] || fail "stat: $out"
(( ${BASH_REMATCH[1]:-0} > 0 && ${BASH_REMATCH[3]:-0} > 0 && ${BASH_REMATCH[4]:-0} <= ${BASH_REMATCH[5]:-0} )) || fail "stat: numbers: $out"
[[ "$(ask "stat 999999")" == "procs=0 pid=0 pss_kb=0 ticks=0 total="* ]] || fail "stat of nobody: $(ask "stat 999999")"
[[ "$(ask "stat 999999" "stat 999999" "stat 999999" | wc -l)" == 3 ]] || fail "stat: not three answers on one connection"
# A process that works for 0.8 s shows as 80 ticks of processor time. It has to live until it
# is read: on a PC with many processes one answer takes a quarter of a second. Another process
# of this user that ends in between takes its ticks out of the sum, so there are five tries.
ticks() { ask "stat $(id -u)" | sed 's/.*ticks=\([0-9]*\).*/\1/'; }
for try in 1 2 3 4 5; do
    t0=$(ticks)
    timeout 20 sh -c 'while :; do :; done' & busy=$!; sleep 0.8
    t1=$(ticks); kill $busy; wait $busy 2>/dev/null
    (( t1 - t0 >= 50 )) && break
done
(( t1 - t0 >= 50 )) || fail "stat: a busy process added only $((t1 - t0)) ticks in 0.8 s, $try times"

# log: the app's own lines and lines that name exactly this package
want='no source|buffer|has died|Displayed com|ANR in com|PlayService'
got="$(asklog "log 1010123 com.example.app V 0")"
[[ "$(grep -cE "$want" <<<"$got")" == 6 && "$(wc -l <<<"$got")" == 6 ]] || fail "log of one app: $got"
[[ "$(asklog "log all W 500" | wc -l)" == 12 ]] || fail "log of all: $(asklog "log all W 500")"
grep -qxF 'logcat -b main,system,crash -v threadtime -v uid *:V' "$w/calls" || fail "log: call for everything: $(cat "$w/calls")"
grep -qxF 'logcat -b main,system,crash -v threadtime -v uid -T 500 *:W' "$w/calls" || fail "log: call with a count: $(cat "$w/calls")"
sleep 0.3; pgrep -f "^sleep 3[0]$" -u "$(id -u)" > /dev/null && fail "logcat still runs after the connection closed"

# exits and clear call the right program with the right words
[[ "$(ask "exits com.example.app")" == "dumpsys activity exit-info com.example.app" ]] || fail "exits: $(ask "exits com.example.app")"
[[ "$(ask "clear com.example.app 10")" == "pm clear --user 10 com.example.app" ]] || fail "clear: $(ask "clear com.example.app 10")"

# What it refuses, without calling anything
: > "$w/calls"
for r in "" "stat" "stat x" "stat -1" "stat 1 2" "log" "log all X 5" "log all W -5" "log 1 a/b W 5" "log all W 5 6" \
         "exits" "exits -h" "exits a;b" "exits a b" "exits ../x" "clear com.example.app" "clear com.example.app all" \
         "clear --user 10" "reboot" "sh -c id"; do
    [[ "$(ask "$r")" == "error: unknown request" ]] || fail "not refused: '$r': $(ask "$r" | head -2)"
done
[[ -s "$w/calls" ]] && fail "a refused request called: $(cat "$w/calls")"
head -c 5000 /dev/zero | tr '\0' 'a' | timeout 5 "$w/helper" --stdin | grep -q . && fail "an endless line got an answer"
echo "failures: $fails"; exit "$fails"
