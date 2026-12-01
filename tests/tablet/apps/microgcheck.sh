#!/usr/bin/env bash
# Task 2: microG on the tablet, read only. TAB_SERIAL=... microgcheck.sh
# One line per check, "ok" or "PROBLEM"; exit code = problems. Needs sigprobe.dex in
# /data/local/tmp (pushed when missing). Works as the shell user; the serial is never printed.
set -uo pipefail
exec < /dev/null
S="${TAB_SERIAL:?set TAB_SERIAL}"; here="$(cd "$(dirname "$0")" && pwd)"
sh_() { adb -s "$S" shell "$@" 2>/dev/null | tr -d '\r'; }
FAKE=f0fd6c5b410f25cb25c3b53346c8972fae30f8ee7411df910480ad6b2d60db83   # MicrogUtils.FAKE_SIGNATURE
problems=0
report() { if [[ "$1" == 0 ]]; then printf 'ok      %-12s %s\n' "$2" "$3"; else printf 'PROBLEM %-12s %s\n' "$2" "$3"; problems=$((problems+1)); fi; }

for p in com.google.android.gms com.android.vending; do
    v="$(sh_ pm path "$p")"
    report "$([[ "$v" == package:/product/app/* ]]; echo $?)" "${p##*.}" "${v:-not installed}"
done
d="$(sh_ dumpsys package com.google.android.gms)"
v="$(grep -m1 'android.permission.ACCESS_FINE_LOCATION: granted=' <<<"$d" | sed 's/^ *//')"
report "$([[ "$v" == *granted=true* && "$v" == *GRANTED_BY_DEFAULT* ]]; echo $?)" permissions "${v:-no location permission line}"
v="$(sh_ dumpsys deviceidle whitelist | grep -m1 'com.google.android.gms')"
report "$([[ -n "$v" ]]; echo $?)" power "${v:-not exempt from battery saving}"
loc="$(sh_ dumpsys location)"
for kind in Network Fused; do
    v="$(grep -o -m1 "com.google.android.gms/[A-Za-z0-9_.]*${kind}[A-Za-z0-9_.]*" <<<"$loc")"
    report "$([[ -n "$v" ]]; echo $?)" "${kind,,}" "${v:-microG is not the ${kind,,} location provider}"
done
[[ -n "$(sh_ 'ls /data/local/tmp/sigprobe.dex')" ]] || adb -s "$S" push "$here/sigprobe.dex" /data/local/tmp/sigprobe.dex >/dev/null 2>&1
v="$(sh_ CLASSPATH=/data/local/tmp/sigprobe.dex app_process / SigProbe com.google.android.gms)"
report "$(grep -q "signatures $FAKE" <<<"$v"; echo $?)" signature "$(tr '\n' ' ' <<<"${v:-no answer}" | cut -c1-160)"
echo "problems: $problems"; exit "$problems"
