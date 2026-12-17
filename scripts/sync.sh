#!/usr/bin/env bash
# Initialise and sync the LineageOS source tree. Runs inside the build container:
#   scripts/container.sh scripts/sync.sh
# Safe to re-run; it resumes an interrupted sync.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$script_dir/env.sh"
require_container

# One-time setup in the container's own home (not your real home).
git config --global user.name  >/dev/null 2>&1 || git config --global user.name  "aosp-build"
git config --global user.email >/dev/null 2>&1 || git config --global user.email "aosp-build@localhost"
git config --global color.ui auto
git config --global trailer.changeid.key "Change-Id"
git lfs install --skip-repo
ccache -M 30G >/dev/null
ccache -o compression=true

mkdir -p "$AOSP_SRC"
cd "$AOSP_SRC"

# build-aosp.sh hides the kernel source's Makefile and applies this project's patches; undo
# both so the tree is clean for repo.
kernel_source_show
revert_project_patches

if [[ ! -d .repo/manifests ]]; then
    # --depth=1: no git history, which cuts the download substantially.
    repo init -u https://github.com/LineageOS/android.git -b "$AOSP_BRANCH" \
        --git-lfs --no-clone-bundle --depth=1 </dev/null
fi

# Projects this repository adds to the tree (manifests/lineage_aosp.xml), each pinned to a
# commit. Copied at every sync, so that a change of the file arrives with the next one.
mkdir -p .repo/local_manifests
cp "$script_dir/../manifests/lineage_aosp.xml" .repo/local_manifests/lineage_aosp.xml

# A project that an earlier attempt initialised but never finished downloading is no longer
# "new" to repo, which then drops --depth=1 and fetches its full history (hundreds of GB for
# the prebuilt toolchains). Make such projects new again before every attempt.
reset_unfetched() {
    repo list > "$HOME/repo-list.txt" </dev/null
    # It names the projects that exist: none yet in the first sync of a new tree.
    [[ -s "$HOME/repo-list.txt" ]] || return 0
    python3 "$script_dir/reset-unfetched.py" --src "$AOSP_SRC" --list "$HOME/repo-list.txt" --apply
}

jobs="${SYNC_JOBS:-8}"
attempt=1
while true; do
    reset_unfetched
    repo sync -c -j"$jobs" --no-tags --no-clone-bundle && break
    (( attempt >= 4 )) && die "repo sync failed $attempt times"
    attempt=$(( attempt + 1 ))
    jobs=4
    echo "=== repo sync failed; attempt $attempt with -j$jobs ==="
    sleep 30
done

echo "=== sync finished: $(date -Is) ==="
du -sh .repo 2>/dev/null || true
