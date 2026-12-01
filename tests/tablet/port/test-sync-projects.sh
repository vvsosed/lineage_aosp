#!/usr/bin/env bash
# Final review (2026-11-30): sync-projects.sh must make never-finished projects new again
# (reset-unfetched.py --apply, on a list of the named projects) before EVERY repo sync attempt,
# as sync.sh does; otherwise a retried fetch of a clone-depth="1" project fetches its whole
# history. Stand-in repo, python3 and git; a throwaway tree; nothing is downloaded.
script="${1:-$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)/scripts/sync-projects.sh}"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
mkdir -p "$w/bin" "$w/src/.repo/manifests" "$w/src/kernel/x"
cat > "$w/bin/repo" <<'S'
#!/usr/bin/env bash
echo "repo $*" >> "$FAKE_LOG"
# like repo: a named project that is not checked out is an error unless -a (missing_ok)
if [[ "$1" == list ]]; then shift; all=; [[ "$1" == -a ]] && { all=1; shift; }
    [[ -n "$all" ]] || { echo "error: project $1 not found" >&2; exit 1; }
    for p in "$@"; do echo "$p : name/${p##*/}"; done; exit 0; fi
if [[ "$1" == sync ]]; then
    n=$(grep -c '^repo sync' "$FAKE_LOG"); (( n >= 2 )) && exit 0 || exit 1   # first attempt fails
fi
S
cat > "$w/bin/python3" <<'S'
#!/usr/bin/env bash
list=""; prev=""; for a in "$@"; do [[ "$prev" == --list ]] && list="$a"; prev="$a"; done
echo "python3 $(basename "$1") ${*:2} | list: $(tr '\n' ';' < "$list" 2>/dev/null)" >> "$FAKE_LOG"
S
cat > "$w/bin/git" <<'S'
#!/usr/bin/env bash
echo 0123456789abcdef0123456789abcdef01234567
S
cat > "$w/bin/sleep" <<'S'
#!/usr/bin/env bash
exit 0
S
chmod +x "$w/bin/"*
out="$(env PATH="$w/bin:$PATH" FAKE_LOG="$w/log" AOSP_IN_CONTAINER=1 AOSP_SRC="$w/src" HOME="$w" bash "$script" kernel/x 2>&1)"; rc=$?
fails=0
[[ $rc == 0 ]] || { echo "FAIL exit $rc"; echo "$out" | tail -5; fails=$((fails+1)); }
syncs=$(grep -c '^repo sync' "$w/log"); resets=$(grep -c '^python3 reset-unfetched.py .*--apply' "$w/log")
[[ $syncs == 2 ]] || { echo "FAIL $syncs sync attempts, want 2"; fails=$((fails+1)); }
# every sync attempt is preceded (since the one before) by a reset on a list of the named project
awk '/^repo sync/ { if (!r) bad=1; r=0 } /^python3 reset-unfetched.py .*--apply .*list: kernel\/x : name\/x;$/ { r=1 } END { exit bad }' "$w/log" \
    || { echo "FAIL a sync attempt without a reset of the named projects before it ($resets resets)"; fails=$((fails+1)); }
grep -q -- "--src $w/src" "$w/log" || { echo "FAIL the reset is not given the tree"; fails=$((fails+1)); }
# Final review (2026-11-30): without --no-manifest-update repo also moves .repo/manifests to the
# branch tip, and projects added there since have no directory: every build then fails.
n_nmu=$(grep -c -E '^repo sync .*(--no-manifest-update|--nmu)( |$)' "$w/log")
[[ $syncs -gt 0 && $n_nmu == "$syncs" ]] || { echo "FAIL $n_nmu of $syncs sync attempts leave the manifest checkout alone"; fails=$((fails+1)); }
echo "--- log:"; sed "s|$w|W|g" "$w/log"
echo "failures: $fails"; exit "$fails"
