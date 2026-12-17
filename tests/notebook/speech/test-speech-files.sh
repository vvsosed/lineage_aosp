#!/usr/bin/env bash
# scripts/speech-files.sh against a stand-in adb, apk-signers and aapt2: only a complete set of
# one version, signed by Google, replaces the files that the build takes.
# The stand-in "APKs" are text files: pkg=, vc=, split=, signer= lines.
set -u
project="${1:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)}"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
fails=0; fail() { echo "FAIL $*"; fails=$((fails+1)); }
pin=f0fd6c5b410f25cb25c3b53346c8972fae30f8ee7411df910480ad6b2d60db83
mkdir -p "$w/bin" "$w/dev" "$w/work/apps"
cat > "$w/bin/adb" <<'EOF2'
#!/usr/bin/env bash
cat > /dev/null 2>&1
[[ "$1" == -s ]] && shift 2
case "$1 $2" in
    "shell pm") for f in "$FAKE_DEV"/*.apk; do [[ -e "$f" ]] && printf 'package:%s\r\n' "$f"; done ;;
    "pull "*) [[ "$2" == *"${FAKE_LOST:-none}"* ]] && { echo "adb: error: connection lost" >&2; exit 1; }; cp "$2" "$3" ;;
    *) echo "unexpected: $*" >&2; exit 9 ;;
esac
EOF2
cat > "$w/bin/apk-signers" <<'EOF2'
#!/usr/bin/env bash
sed -n 's/^signer=/v3 /p' "$1" | grep . || exit 1
EOF2
cat > "$w/bin/aapt2" <<'EOF2'
#!/usr/bin/env bash
s="$(sed -n 's/^split=//p' "$3")"
echo "package: name='$(sed -n 's/^pkg=//p' "$3")' versionCode='$(sed -n 's/^vc=//p' "$3")' versionName=''${s:+ split='$s'}"
EOF2
chmod +x "$w/bin/"*
apk() { printf 'pkg=%s\nvc=%s\nsplit=%s\nsigner=%s\n' "${5:-com.google.android.tts}" "$2" "$3" "${4:-$pin}" > "$w/dev/$1"; }
device() {   # $1 = version; as an image that has the engine names its files
    rm -f "$w/dev/"*; apk GoogleTtsPrebuilt.apk "$1" ""; local s
    for s in config.en config.hdpi config.x86_64; do apk "split_$s.apk" "$1" "$s"; done
}
run() { AOSP_WORK="$w/work" FAKE_DEV="$w/dev" ADB="$w/bin/adb" APK_SIGNERS="$w/bin/apk-signers" AAPT2="$w/bin/aapt2" "$project/scripts/speech-files.sh" "$@" 2>&1; }
dir="$w/work/apps/googletts"
state() { ( cd "$dir" 2>/dev/null && grep -H ^vc= ./*.apk | sort; sha256sum --check --quiet SHA256SUMS 2>&1 ); }

device 100; out="$(run localhost)" || fail "a good set: $out"
[[ "$(LC_ALL=C ls "$dir" | tr '\n' ' ')" == "SHA256SUMS base.apk split_config.en.apk split_config.hdpi.apk split_config.x86_64.apk " ]] || fail "a good set: $(ls "$dir")"
[[ "$(state | grep -c '=100')" == 4 ]] || fail "a good set: $(state)"
before="$(state)"

refused() {   # $1 = the case, $2 = what the message must name; the files must stay as they were
    out="$(run localhost)" && fail "$1: taken"
    grep -q "ERROR.*$2" <<<"$out" || fail "$1: not explained: $out"
    [[ "$(state)" == "$before" ]] || fail "$1: the files changed"
    [[ "$(ls "$w/work/apps")" == googletts ]] || fail "$1: left behind: $(ls "$w/work/apps")"
}
device 200; FAKE_LOST=x86_64 refused "connection lost in the middle" "x86_64"
device 200; apk split_config.x86_64.apk 100 config.x86_64; refused "files of two versions" "100"
device 200; rm "$w/dev/split_config.hdpi.apk"; apk split_config.xhdpi.apk 200 config.xhdpi; refused "a device of another density" "xhdpi"
device 200; rm "$w/dev/split_config.en.apk"; refused "a part missing" "split_config.en.apk"
device 200; apk split_config.en.apk 200 config.en "${pin/f0/00}"; refused "another signer" "Google"
device 200; apk GoogleTtsPrebuilt.apk 200 "" "$pin" com.example; refused "another app" "com.example"
rm -f "$w/dev/"*; refused "no engine on the device" "com.google.android.tts"

out="$(device 100; run localhost)" || fail "the same version: $out"
[[ "$(ls "$w/work/apps")" == googletts ]] || fail "the same version made a copy"
device 200; out="$(run localhost)" || fail "a newer version: $out"
[[ "$(state | grep -c '=200')" == 4 ]] || fail "a newer version: $(state)"
[[ "$(grep -l vc=100 "$w/work/apps/googletts-100/"*.apk | wc -l)" == 4 ]] || fail "the version before it was not kept"

out="$(AOSP_OUT="$w/none" AOSP_WORK="$w/work" AAPT2="$w/bin/aapt2" "$project/scripts/speech-files.sh" --check 2>&1)" && fail "no signing tool: passed"
grep -q 'ERROR: cannot check signatures' <<<"$out" || fail "no signing tool: $out"

out="$(run --check)" || fail "--check on good files: $out"
echo more >> "$dir/base.apk"; run --check > /dev/null && fail "--check: a changed file passed"
echo "failures: $fails"; exit "$fails"
