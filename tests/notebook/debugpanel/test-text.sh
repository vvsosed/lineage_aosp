#!/usr/bin/env bash
# What the launcher's debug panel reads out of the log, of the processes' numbers and of
# Android's list of exits: DebugText.java, taken from the patch, on this PC.
#   tests/notebook/debugpanel/test-text.sh   (exit code = failures)
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; repo="$(git -C "$here" rev-parse --show-toplevel)"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
patch="$(echo "$repo"/patches/packages/apps/Car/Launcher/0002-*.patch)"
(cd "$w" && git init -q . && git apply --include='*/homescreen/debug/DebugText.java' "$patch") || { echo "the patch has no DebugText.java"; exit 1; }
javac -Xlint:all -Werror -d "$w/classes" "$w"/app/src/com/android/car/carlauncher/homescreen/debug/DebugText.java "$here/DebugTextTest.java" || exit 1
java -cp "$w/classes" com.android.car.carlauncher.homescreen.debug.DebugTextTest
