#!/usr/bin/env bash
# scripts/sync.sh on a new PC: in an empty folder the first sync must start (until 2026-12-17 it
# ended with "no projects": `repo list` names only projects that exist already), and a project
# that an interrupted sync left without its download is made new again before the next one. In a
# copy of scripts/ with a home and a tree of its own; repo, ccache and git-lfs are stand-ins.
# Host side, no network:  tests/settings/test-first-sync.sh   (exit code = failures)
set -u
repo="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
cd "$w" || exit 1
fails=0
fail() { echo "FAIL $*"; fails=$((fails + 1)); }
mkdir -p "$w/project" "$w/home" "$w/bin"
cp -r "$repo/scripts" "$repo/manifests" "$w/project/"       # without local.env and patches
cat > "$w/bin/repo" <<'REPO'
#!/bin/sh
echo "repo $1" >> "$LOG"
case "$1" in
    init) mkdir -p .repo/manifests ;;
    list) if [ -d .repo/projects/a.git ]; then echo "a : name/a"; fi ;;
    sync) if [ -d .repo/projects/a.git ]; then echo "a is not new" >> "$LOG"; fi ;;
esac
REPO
printf '#!/bin/sh\nexit 0\n' | tee "$w/bin/ccache" > "$w/bin/git-lfs"
chmod +x "$w/bin/"*
sync() {   # every folder is named here, all below $w
    : > "$w/log"
    env -i PATH="$w/bin:$PATH" HOME="$w/home" LOG="$w/log" AOSP_IN_CONTAINER=1 \
        AOSP_ROOT="$w/disk" AOSP_WORK="$w/work" bash "$w/project/scripts/sync.sh" > "$w/out" 2>&1
}
sync || fail "the first sync in an empty folder: exit $?: $(tail -n 1 "$w/out")"
[[ "$(grep -c '^repo sync' "$w/log")" == 1 ]] || fail "the first sync never reached 'repo sync' ($(tr '\n' ',' < "$w/log"))"
[[ -f "$w/disk/lineage-24.0/.repo/local_manifests/lineage_aosp.xml" ]] || fail "this project's manifest is not in the tree"

# An interrupted download: the folders of the project are there, without any object.
mkdir -p "$w/disk/lineage-24.0/.repo/projects/a.git" "$w/disk/lineage-24.0/.repo/project-objects/name/a.git/objects/pack"
sync || fail "a sync after an interrupted one: exit $?: $(tail -n 1 "$w/out")"
grep -q 'a is not new' "$w/log" && fail "an unfinished project was not reset before 'repo sync'"
grep -q '^repo init' "$w/log" && fail "a second sync runs repo init again"
echo "failures: $fails"
exit "$fails"
