#!/usr/bin/env bash
# Task 4: scripts/tab-apps.sh against a stand-in adb (a phone and the tablet), apk-signers and aapt2.
# The stand-in "APKs" are text files: pkg=, vc=, signer= lines, which the stand-in tools read.
# Each case names the production behaviour it pins.
set -u
script="${1:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)/scripts/tab-apps.sh}"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
mkdir -p "$w/bin"
TAB=SN0TAB12345   # the tablet's serial; must never be printed
cat > "$w/bin/adb" <<'EOF2'
#!/usr/bin/env bash
cat > /dev/null 2>&1   # like adb, it reads its standard input (final review: a background cat read nothing)
if [[ "$1" == devices ]]; then
    echo "List of devices attached"; printf 'PH0NE999\tdevice\n'
    [[ "${FAKE_NO_TAB:-}" == 1 ]] || printf '%s\tdevice\n' "$FAKE_TAB"; exit 0; fi
[[ "$1" == -s ]] && { s="$2"; shift 2; }
if [[ "$1" == install ]]; then
    echo "install $s ${*: -1}" >> "$FAKE_LOG"
    if [[ "${*: -1}" == *"${FAKE_FAIL_INSTALL:-none}"* ]]; then echo "Failure [INSTALL_FAILED_TEST on $s]"; exit 1; fi
    echo "Performing Streamed Install"; echo Success; exit 0
fi
shift   # shell
case "$*" in
    "getprop ro.product.device") [[ "$s" == PH0NE999 ]] && echo oriole || echo J606L ;;
    "pm list packages --show-versioncode "*)
        p="${*: -1}"
        # substring matches, as pm does: a look-alike package must not be taken for the app
        [[ "$p" == com.google.android.youtube ]] && echo "package:com.google.android.youtube.tv versionCode:9999999999"
        while IFS== read -r k v; do [[ "$k" == "$p" ]] && echo "package:$p versionCode:$v"; done <<<"${FAKE_INSTALLED:-}" ;;
    *) echo "unexpected: -s $s $*" >> "$FAKE_LOG" ;;
esac
EOF2
cat > "$w/bin/apk-signers" <<'EOF2'
#!/usr/bin/env bash
# stand-in for scripts/apk-signers.java: "<scheme> <sha256>" per verified signer
[[ $# == 1 ]] || { echo "unexpected apk-signers $*" >> "$FAKE_LOG"; exit 2; }
grep -q '^corrupt' "$1" && { echo "does not verify" >&2; exit 1; }
for d in $(sed -n 's/^signer=//p' "$1"); do echo "v2 $d"; done
EOF2
cat > "$w/bin/aapt2" <<'EOF2'
#!/usr/bin/env bash
[[ "$1 $2" == "dump badging" ]] || { echo "unexpected aapt2 $*" >> "$FAKE_LOG"; exit 2; }
echo "package: name='$(sed -n 's/^pkg=//p' "$3")' versionCode='$(sed -n 's/^vc=//p' "$3")' versionName='1.0' platformBuildVersionName='17'"
echo "sdkVersion:'26'"
EOF2
chmod +x "$w/bin/"*

pins=(aurora:com.aurora.store:4c626157ad02bda3401a7263555f68a79663fc3e13a4d4369a12570941aa280f
      googlemaps:com.google.android.apps.maps:f0fd6c5b410f25cb25c3b53346c8972fae30f8ee7411df910480ad6b2d60db83
      youtube:com.google.android.youtube:3d7a1223019aa39d9ea0e3436ab7c0896bfb4fb679f4de5fe7c23f326c8f994a
      vlc:org.videolan.vlc:c8768d2cea0c4b622e419b4b4715981946821e4ebc035fb41776cad395a7f68e
      firefox:org.mozilla.firefox:a78b62a5165b4494b2fead9e76a280d22d937fee6251aece599446b2ea319b04)
mkapps() {   # fresh app folders: two files per app (the older must not be chosen), real SHA256SUMS
    rm -rf "$w/apps"
    for e in "${pins[@]}"; do
        IFS=: read -r d p s <<<"$e"; mkdir -p "$w/apps/$d"
        printf 'pkg=%s\nvc=100\nsigner=%s\n' "$p" "$s" > "$w/apps/$d/$d-1.9.apk"
        printf 'pkg=%s\nvc=200\nsigner=0000\nsigner=%s\n' "$p" "$s" > "$w/apps/$d/$d-1.10.apk"   # newer by version sort; two signers, one pinned
        (cd "$w/apps/$d" && sha256sum *.apk > SHA256SUMS)
    done
}
fails=0; fail() { echo "FAIL $*"; fails=$((fails+1)); }
run() {   # $1 = case name, rest: arguments; sets out, rc, log
    : > "$w/log"
    out="$(env PATH="$w/bin:$PATH" TAB_APPS="$w/apps" APK_SIGNERS=apk-signers AAPT2=aapt2 FAKE_LOG="$w/log" FAKE_TAB=$TAB "${@:2}" "$script" ${ARGS:-} 2>&1 < /dev/null)"; rc=$?
    log="$(cat "$w/log")"
    echo "$out" | sed "s/^/  $1: /"
    grep -q "$TAB" <<<"$out" && fail "$1: (g) the serial was printed"
    grep -q unexpected <<<"$log" && fail "$1: unexpected tool call: $(grep unexpected <<<"$log" | head -2)"
}

# (a)(h) phone and tablet: all five go to the tablet, newest file of each, in the fixed order
mkapps; run a
[[ $rc == 0 ]] || fail "a: exit $rc"
want="$(for d in aurora googlemaps youtube vlc firefox; do echo "install $TAB $w/apps/$d/$d-1.10.apk"; done)"
[[ "$log" == "$want" ]] || fail "a/h: installs were:"$'\n'"$log"
[[ "$(grep -c '^installed\|installed ' <<<"$out")" -ge 5 ]] || fail "a: fewer than five 'installed' lines"

# (b) no tablet: an error, nothing installed (the phone is never a target)
mkapps; run b FAKE_NO_TAB=1
[[ $rc != 0 ]] || fail "b: exit 0 without a tablet"
grep -q '^install' <<<"$log" && fail "b: installed without a tablet"

# (c)(d) a wrong signer (vlc), a changed file (firefox), another package under a folder's name
# (youtube), a file that does not verify (aurora): those four refused, Maps installed, exit 4
mkapps
sed -i 's/^signer=c876.*/signer=1111/' "$w/apps/vlc/vlc-1.10.apk"; (cd "$w/apps/vlc" && sha256sum *.apk > SHA256SUMS)
echo tampered >> "$w/apps/firefox/firefox-1.10.apk"
sed -i 's/^pkg=.*/pkg=com.evil.youtube/' "$w/apps/youtube/youtube-1.10.apk"; (cd "$w/apps/youtube" && sha256sum *.apk > SHA256SUMS)
sed -i '1i corrupt' "$w/apps/aurora/aurora-1.10.apk"; (cd "$w/apps/aurora" && sha256sum *.apk > SHA256SUMS)
run c
[[ $rc == 4 ]] || fail "c: exit $rc, want 4"
for d in vlc firefox youtube aurora; do grep -q "REFUSED" <<<"$(grep -i "$d" <<<"$out")" || fail "c: $d not refused"; done
[[ "$log" == "install $TAB $w/apps/googlemaps/googlemaps-1.10.apk" ]] || fail "c: installs were: $log"

# (e) installed equal (youtube 200) or newer (aurora 300, updated by itself): skipped, no downgrade
mkapps; run e FAKE_INSTALLED=$'com.google.android.youtube=200\ncom.aurora.store=300\norg.videolan.vlc=150'
[[ $rc == 0 ]] || fail "e: exit $rc"
grep -q -E 'youtube.*up to date' <<<"$out" || fail "e: youtube not 'up to date'"
grep -q -E 'aurora.*up to date' <<<"$out" || fail "e: aurora not 'up to date'"
grep -q -E 'youtube|aurora' <<<"$log" && fail "e: installed over an equal or newer version"
grep -q "vlc-1.10.apk" <<<"$log" || fail "e: vlc 150 -> 200 not installed"

# (f) --dry-run: every check, no install
mkapps; ARGS=--dry-run run f
[[ $rc == 0 ]] || fail "f: exit $rc"
grep -q '^install' <<<"$log" && fail "f: installed in a dry run"
[[ "$(grep -c 'would install' <<<"$out")" == 5 ]] || fail "f: not five 'would install' lines"

# (i) adb install fails for one app: counted, the serial not printed (adb's message names it)
mkapps; run i FAKE_FAIL_INSTALL=firefox
[[ $rc == 1 ]] || fail "i: exit $rc, want 1"
grep -q -E 'firefox.*FAILED' <<<"$out" || fail "i: no FAILED line for firefox"

# (j) a missing SHA256SUMS line: refused
mkapps; sed -i '/vlc-1.10/d' "$w/apps/vlc/SHA256SUMS"; run j
[[ $rc == 1 ]] || fail "j: exit $rc, want 1"
grep -q -E 'vlc.*REFUSED' <<<"$out" || fail "j: vlc not refused"

# (k) TAB_SERIAL naming the phone: refused, nothing installed (written after the code: regression guard)
mkapps; run k TAB_SERIAL=PH0NE999
[[ $rc != 0 ]] || fail "k: exit 0 with TAB_SERIAL on the phone"
grep -q '^install' <<<"$log" && fail "k: installed on the phone"

echo "failures: $fails"; exit "$fails"
