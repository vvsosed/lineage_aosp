#!/usr/bin/env bash
# The state of the tablet's speaker path, read as root (adb root on a debuggable boot), into
# OUTDIR/LABEL-*.txt. Reads only: the four Awinic amplifiers' registers and attributes, the
# mixer controls (tinymix in /data/local/tmp), the running PCMs, the kernel log.
#   awstate.sh OUTDIR LABEL [tone]   with "tone": the registers are read while SoundCheck plays
set -uo pipefail
exec < /dev/null
out="$1"; label="$2"; mode="${3:-}"
mkdir -p "$out"
S=$(adb devices | awk 'NR>1 && $2=="device"{print $1}' | head -1)
sh_() { adb -s "$S" shell "$@" | tr -d '\r'; }
[[ "$(sh_ id -u)" == 0 ]] || { echo "adb is not root"; exit 2; }
regs() {
    sh_ 'for d in 0-0034 0-0035 0-0036 0-0037; do p=/sys/bus/i2c/devices/$d; echo "== $d"; cat $p/reg; echo "dsp_re: $(cat $p/dsp_re 2>&1)"; for a in re_show f0_show monitor; do [ -e $p/$a ] && echo "$a: $(cat $p/$a 2>&1 | tr "\n" " ")"; done; done'
}
if [[ "$mode" == tone ]]; then
    sh_ 'CLASSPATH=/data/local/tmp/soundcheck.dex app_process / SoundCheck 1000 2.5 0.25 2>&1 | grep RESULT' > "$out/$label-sound.txt" &
    sleep 1.8
    regs > "$out/$label-regs-playing.txt"
    sh_ 'cat /proc/asound/pcm; for s in /proc/asound/card0/pcm*/sub0; do st=$(cat $s/status 2>/dev/null); [ "$st" != closed ] && echo "$s: $(echo $st | head -c 200)"; done' > "$out/$label-pcm-playing.txt"
    sh_ '/data/local/tmp/tinymix -D 0 2>&1' > "$out/$label-mixer-playing.txt"
    wait
    cat "$out/$label-sound.txt"
else
    regs > "$out/$label-regs.txt"
    sh_ '/data/local/tmp/tinymix -D 0 2>&1' > "$out/$label-mixer.txt"
fi
sh_ 'dmesg' > "$out/$label-dmesg.txt"
echo "$label: $(wc -l < "$out/$label-dmesg.txt") kernel lines; files in $out"
