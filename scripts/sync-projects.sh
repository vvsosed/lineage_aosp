#!/usr/bin/env bash
# Fetch or update only the named projects of the tree, for instance one that
# manifests/lineage_aosp.xml has just gained. Runs inside the build container:
#   scripts/container.sh scripts/sync-projects.sh kernel/lenovo/sm6115 [PROJECT...]
#
# Unlike sync.sh it moves nothing else: the rest of the tree (and with it the notebook's
# build) stays as it is, the manifest checkout too (--no-manifest-update: otherwise repo moves
# .repo/manifests to the branch tip, and a project added there since has no directory, which
# stops every build at build-manifest.xml), and no patch of this project is taken out. A project that has
# patches here (patches/<path>/) is refused, because repo would reset it under them; use
# sync.sh for those.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$script_dir/env.sh"
require_container

[[ $# -gt 0 ]] || die "name the projects to sync (paths in the tree), e.g. kernel/lenovo/sm6115"
for p in "$@"; do
    [[ ! -d "$script_dir/../patches/$p" ]] \
        || die "$p has patches in this project (patches/$p); sync it with sync.sh instead"
done

cd "$AOSP_SRC"
[[ -d .repo/manifests ]] || die "no repo checkout in $AOSP_SRC; run sync.sh first"

mkdir -p .repo/local_manifests
cp "$script_dir/../manifests/lineage_aosp.xml" .repo/local_manifests/lineage_aosp.xml

# As in sync.sh: a project that an attempt created but never finished downloading is no longer
# "new" to repo, which then drops --depth=1 and fetches its full history (hours here). Make the
# named projects new again before every attempt; finished downloads are never removed.
reset_unfetched() {
    # -a: a project that was never fetched is named too (plain "repo list" refuses it)
    repo list -a "$@" > "$HOME/repo-list-projects.txt" </dev/null
    python3 "$script_dir/reset-unfetched.py" --src "$AOSP_SRC" --list "$HOME/repo-list-projects.txt" --apply
}

attempt=1
while true; do
    reset_unfetched "$@"
    repo sync -c --no-tags --no-clone-bundle --no-manifest-update "$@" && break
    (( attempt >= 3 )) && die "repo sync of $* failed $attempt times"
    attempt=$(( attempt + 1 ))
    echo "=== repo sync failed; attempt $attempt ==="
    sleep 30
done
for p in "$@"; do
    echo "=== $p: $(git -C "$p" rev-parse HEAD) ==="
done
echo "=== sync of $* finished: $(date -Is) ==="
