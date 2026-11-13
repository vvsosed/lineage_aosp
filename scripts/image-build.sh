#!/usr/bin/env bash
# Build the Docker image used for syncing and building.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$here/scripts/env.sh"

docker build \
    --build-arg HOST_UID="$(id -u)" \
    --build-arg HOST_GID="$(id -g)" \
    -t "$AOSP_IMAGE" \
    "$here/docker"
