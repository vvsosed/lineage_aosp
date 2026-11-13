#!/usr/bin/env bash
# Initialise and sync the LineageOS source tree. Runs inside the build container:
#   scripts/container.sh scripts/sync.sh
# Safe to re-run; it resumes an interrupted sync.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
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

if [[ ! -d .repo/manifests ]]; then
    # --depth=1: no git history, which cuts the download substantially.
    repo init -u https://github.com/LineageOS/android.git -b "$AOSP_BRANCH" \
        --git-lfs --no-clone-bundle --depth=1 </dev/null
fi

jobs="${SYNC_JOBS:-8}"
attempt=1
until repo sync -c -j"$jobs" --no-tags --no-clone-bundle; do
    (( attempt >= 4 )) && die "repo sync failed $attempt times"
    attempt=$(( attempt + 1 ))
    jobs=4
    echo "=== repo sync failed; attempt $attempt with -j$jobs ==="
    sleep 30
done

echo "=== sync finished: $(date -Is) ==="
du -sh .repo 2>/dev/null || true
