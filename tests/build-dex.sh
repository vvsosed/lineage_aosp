#!/usr/bin/env bash
# Builds the programs that the tests run on a device with app_process: each NAME.java below
# becomes the .dex beside it that the test scripts push to /data/local/tmp. The .dex files are
# not in git (.gitignore); run this once after a clone and after a change of a .java file.
#
#   tests/build-dex.sh [NAME.java ...]      without arguments: all of them
#
# Needs the source tree (the SDK's android.jar) and a build output (d8), any product's.
# The programs reach hidden classes by reflection, so the SDK is all they are compiled against.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$here/../scripts/env.sh"
require_source
SRC="$AOSP_SRC"
OUT="$AOSP_OUT"
sdk="$SRC/prebuilts/sdk/current/public/android.jar"
d8="$OUT/host/linux-x86/bin/d8"
[[ -f "$sdk" ]] || { echo "ERROR: no $sdk (AOSP_SRC)" >&2; exit 1; }
[[ -x "$d8" ]] || { echo "ERROR: no $d8 (AOSP_OUT: a build output of any product)" >&2; exit 1; }

# source (below tests/) : name of the .dex beside it
all=(
    notebook/debugpanel/SocketProbe.java:panelprobe.dex
    notebook/hwdec/CodecProbe.java:codecprobe.dex
    notebook/micgain/MicGainProbe.java:micgain.dex
    notebook/mouse-wheel/Pinch.java:pinch.dex
    tablet/apps/SigProbe.java:sigprobe.dex
    tablet/car/speakers/StereoTone.java:stereotone.dex
    tablet/ffmpeg/CodecProbe.java:codecprobe.dex
    tablet/sound/SoundCheck.java:soundcheck.dex
)
want=("$@")
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
n=0
for pair in "${all[@]}"; do
    java="${pair%%:*}" dex="${pair#*:}"
    if (( ${#want[@]} )); then
        hit=; for w in "${want[@]}"; do [[ "$java" == *"${w#tests/}" ]] && hit=1; done
        [[ -n "$hit" ]] || continue
    fi
    c="$work/$n"; mkdir -p "$c/cls" "$c/dex"; n=$((n + 1))
    javac --release 17 -nowarn -Xlint:-options -cp "$sdk" -d "$c/cls" "$here/$java"
    mapfile -t classes < <(find "$c/cls" -name '*.class')
    "$d8" --min-api 30 --lib "$sdk" --output "$c/dex" "${classes[@]}"
    command cp -f "$c/dex/classes.dex" "$here/$(dirname "$java")/$dex"
    echo "built tests/$(dirname "$java")/$dex"
done
(( n )) || { echo "ERROR: no source matches ${want[*]}" >&2; exit 1; }
