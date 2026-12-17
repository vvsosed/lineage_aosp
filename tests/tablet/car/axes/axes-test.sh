#!/usr/bin/env bash
# Builds and runs axes_test.cpp on the host against the sensor service's SensorAxesTurn.h in the
# source tree (this project's patch frameworks/native/0001).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../../scripts/env.sh"
require_source
SRC="$AOSP_SRC"
here="$(cd "$(dirname "$0")" && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
g++ -std=c++17 -Wall -Wextra -Werror \
    -I"$SRC/frameworks/native/services/sensorservice" \
    -I"$SRC/hardware/libhardware/include_all" -I"$SRC/hardware/libhardware/include" \
    -I"$SRC/system/core/libcutils/include" -I"$SRC/system/core/libsystem/include" \
    -include cstring "$here/axes_test.cpp" -o "$out/axes_test"
"$out/axes_test"
