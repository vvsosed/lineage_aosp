#!/usr/bin/env bash
# Run a command, or an interactive shell, inside the build container.
#
#   scripts/container.sh                           interactive shell in the source tree
#   scripts/container.sh scripts/sync.sh           run a project script (relative paths
#                                                  are resolved against this project)
#   scripts/container.sh -d NAME scripts/sync.sh   detached container called NAME;
#                                                  output goes to $AOSP_WORK/logs/NAME.log
#
# Detached containers are kept after they exit so their exit code can be read:
#   docker wait NAME; docker inspect -f '{{.State.ExitCode}}' NAME
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$here/scripts/env.sh"
require_source

detach_name=""
if [[ "${1:-}" == "-d" ]]; then
    [[ $# -ge 3 ]] || die "usage: container.sh -d NAME command..."
    detach_name="$2"
    shift 2
fi

# $AOSP_SRC/out is only a mount point: the output directory ($AOSP_OUT) is mounted
# over it. It must exist beforehand, or Docker creates it owned by root.
mkdir -p "$AOSP_SRC/out" "$AOSP_OUT" "$AOSP_WORK"/{ccache,home,logs,vm}

# A project script given by relative path is run from the project mount.
if [[ $# -gt 0 && "$1" != /* && -f "$here/$1" ]]; then
    set -- "$here/$1" "${@:2}"
fi

args=(
    --init
    --user "$(id -u):$(id -g)"
    --hostname aosp-build
    --ulimit nofile=65536:65536
    -v "$AOSP_ROOT:$AOSP_ROOT"
    -v "$AOSP_WORK:$AOSP_WORK"
    -v "$AOSP_OUT:$AOSP_SRC/out"
    -v "$here:$here:ro"
    -w "$AOSP_SRC"
    -e HOME="$AOSP_WORK/home"
    -e USER=build
    -e AOSP_IN_CONTAINER=1
    -e AOSP_ROOT="$AOSP_ROOT"
    -e AOSP_BRANCH="$AOSP_BRANCH"
    -e AOSP_SRC="$AOSP_SRC"
    -e KERNEL_STASH="$KERNEL_STASH"
    -e AOSP_WORK="$AOSP_WORK"
    -e AOSP_OUT="$AOSP_OUT"
    -e AOSP_TAB="$AOSP_TAB"
    -e SOONG_BUILD_GOMEMLIMIT="${SOONG_BUILD_GOMEMLIMIT:-}"
    -e SOONG_BUILD_GOGC="${SOONG_BUILD_GOGC:-}"
    -e J606L_SELINUX_PERMISSIVE="${J606L_SELINUX_PERMISSIVE:-}"
    -e J606L_WIDEVINE_L3="${J606L_WIDEVINE_L3:-}"
    -e VM_DIR="$VM_DIR"
    -e AOSP_DEVICE="$AOSP_DEVICE"
    -e AOSP_PRODUCT="$AOSP_PRODUCT"
    -e AOSP_VARIANT="$AOSP_VARIANT"
    -e USE_CCACHE=1
    -e CCACHE_EXEC=/usr/bin/ccache
    -e CCACHE_DIR="$AOSP_WORK/ccache"
    # Passed through only when set on the host:
    -e SYNC_JOBS
    -e BUILD_JOBS
    -e PRODUCT_PREFIX
    -e TARGET_NO_KERNEL_OVERRIDE
)

if [[ -n "$detach_name" ]]; then
    state="$(docker inspect -f '{{.State.Status}}' "$detach_name" 2>/dev/null || true)"
    if [[ "$state" == "running" ]]; then
        die "container '$detach_name' is already running (docker logs / docker stop $detach_name)"
    elif [[ -n "$state" ]]; then
        docker rm "$detach_name" >/dev/null
    fi
    log="$AOSP_WORK/logs/$detach_name.log"
    docker run -d --name "$detach_name" "${args[@]}" -e AOSP_LOG="$log" "$AOSP_IMAGE" \
        bash -c 'exec "$@" >"$AOSP_LOG" 2>&1' _ "$@" >/dev/null
    echo "started container '$detach_name'; log: $log"
else
    tty=()
    [[ -t 0 && -t 1 ]] && tty=(-it)
    if [[ $# -eq 0 ]]; then set -- bash; fi
    exec docker run --rm "${tty[@]}" "${args[@]}" "$AOSP_IMAGE" "$@"
fi
