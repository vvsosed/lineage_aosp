#!/bin/bash
# Checks the microphone gain path (Recorder -> audio parameters -> parser -> audio service ->
# mixer) on a running device, with MicGainProbe in the role of the app. Exits 0 only when every
# check passes. It changes the gain for a moment and puts the values it found back.
#   check-micgain.sh ADDRESS notebook|vm
set -u
S="${1:?address, e.g. localhost:5555}"; KIND="${2:?notebook or vm}"
DIR="$(cd "$(dirname "$0")" && pwd)"
fails=0
a() { adb -s "$S" shell "$@" | tr -d '\r'; }
pass() { echo "PASS $*"; }
fail() { echo "FAIL $*"; fails=$((fails + 1)); }
# probe_get KEYS: the answer without the brackets
probe_get() { a "su 0 sh -c 'CLASSPATH=/data/local/tmp/micgain.dex app_process / MicGainProbe get \"$1\"'" | sed -n 's/^\[\(.*\)\]$/\1/p'; }
probe_set() { a "su 0 sh -c 'CLASSPATH=/data/local/tmp/micgain.dex app_process / MicGainProbe set \"$1\"'" >/dev/null; }
# value KEY ANSWER: the value of KEY in a "k=v;k=v" answer, empty when absent
value() { tr ';' '\n' <<< "$2" | sed -n "s/^$1=//p"; }
get1() { value "$1" "$(probe_get "$1")"; }
# tinymix_value CONTROL: "N N"
tinymix_value() { a "su 0 tinymix -D 0 \"$1\"" | sed -n 's/^[^:]*: \([0-9 ]*[0-9]\).*/\1/p'; }
# expect NAME GOT WANTED: a comparison that cannot pass on an empty reading
expect() {
    if [ -z "$2" ]; then fail "$1: empty reading (wanted '$3')"
    elif [ "$2" = "$3" ]; then pass "$1: $2"
    else fail "$1: got '$2', wanted '$3'"; fi
}

adb -s "$S" push "$DIR/micgain.dex" /data/local/tmp/micgain.dex >/dev/null || { echo "FAIL push"; exit 1; }

both="$(probe_get 'mainline_mic_level_range;mainline_mic_boost_range')"
echo "answer to both ranges: [$both]"
level_range="$(value mainline_mic_level_range "$both")"
boost_range="$(value mainline_mic_boost_range "$both")"

case "$KIND" in
notebook)
    expect "level range" "$level_range" "-17.25,30,0.75"
    expect "boost range" "$boost_range" "0,30,10"
    level0="$(get1 mainline_mic_level)"; boost0="$(get1 mainline_mic_boost)"
    [ -n "$level0" ] && [ -n "$boost0" ] && pass "values before: level $level0, boost $boost0" \
        || fail "values before: level '$level0', boost '$boost0'"
    probe_set "mainline_mic_level=25"
    expect "level after setting 25" "$(get1 mainline_mic_level)" "24.75"
    expect "tinymix Capture Volume" "$(tinymix_value 'Capture Volume')" "56 56"
    probe_set "mainline_mic_boost=12"
    expect "boost after setting 12" "$(get1 mainline_mic_boost)" "10"
    expect "tinymix Internal Mic Boost Volume" "$(tinymix_value 'Internal Mic Boost Volume')" "1 1"
    expect "stored level" "$(a 'su 0 getprop persist.vendor.audio.mainline.mic_level_db')" "24.75"
    if [ -n "$level0" ] && [ -n "$boost0" ]; then
        probe_set "mainline_mic_level=$level0"; probe_set "mainline_mic_boost=$boost0"
        expect "level restored" "$(get1 mainline_mic_level)" "$level0"
        expect "boost restored" "$(get1 mainline_mic_boost)" "$boost0"
    fi
    ;;
vm)
    [ -n "$level_range" ] && pass "level range: $level_range" || fail "level range: empty reading"
    if [ -n "$both" ] && [ -z "$boost_range" ]; then pass "boost range absent (the answer was not empty)"
    else fail "boost range: answer '$both'"; fi
    max="${level_range#*,}"; max="${max%%,*}"
    level0="$(get1 mainline_mic_level)"
    [ -n "$level0" ] && pass "level before: $level0" || fail "level before: empty reading"
    if [ -n "$level_range" ]; then
        probe_set "mainline_mic_level=$max"
        expect "level after setting the maximum" "$(get1 mainline_mic_level)" "$max"
        expect "stored level" "$(a 'su 0 getprop persist.vendor.audio.mainline.mic_level_db')" "$max"
    fi
    if [ -n "$level0" ]; then
        probe_set "mainline_mic_level=$level0"
        expect "level restored" "$(get1 mainline_mic_level)" "$level0"
    fi
    ;;
*) echo "kind must be notebook or vm"; exit 2 ;;
esac
echo "failures: $fails"
[ "$fails" -eq 0 ]
