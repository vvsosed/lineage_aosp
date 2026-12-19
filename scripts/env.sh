# Shared settings for all scripts. Source this file; do not execute it. Python scripts, and a
# shell that is not bash, get the same values from scripts/env_settings.py.
# What differs from PC to PC is in local.env (template: local.env.example); every value can
# also be set in the environment, for one command or for good.

die() { echo "ERROR: $*" >&2; exit 1; }

# --- This PC: local.env -------------------------------------------------------
# NAME=value lines in the project folder, for any variable that the scripts read; git ignores the
# file. A variable that is already set in the environment wins, so a single command can differ
# (AOSP_DEVICE=J606L scripts/container.sh ...), and inside the container the values that
# container.sh passes win. Read, not sourced: only "~" at the start and $HOME are replaced.
_read_local_env() {
    local file="$1" line name value n=0
    [[ -f "$file" ]] || return 0
    while IFS= read -r line || [[ -n "$line" ]]; do
        n=$((n + 1))
        line="${line%$'\r'}"
        [[ ! "$line" =~ ^[[:space:]]*(#|$) ]] || continue
        [[ "$line" =~ ^[[:space:]]*(export[[:space:]]+)?([A-Z_][A-Z0-9_]*)=(.*)$ ]] \
            || die "$file, line $n: not NAME=value: $line"
        name="${BASH_REMATCH[2]}" value="${BASH_REMATCH[3]}"
        if [[ "$value" =~ ^\"([^\"]*)\"[[:space:]]*(#.*)?$ || "$value" =~ ^\'([^\']*)\'[[:space:]]*(#.*)?$ ]]; then
            value="${BASH_REMATCH[1]}"
        else
            [[ "$value" != "#"* ]] || value=""
            value="${value%%[[:space:]]#*}"                   # a comment after the value
            value="${value%"${value##*[![:space:]]}"}"        # spaces at the end
        fi
        [[ "$value" != "~" && "$value" != "~/"* ]] || value="$HOME${value#\~}"
        value="${value//\$HOME/$HOME}"
        value="${value//\$\{HOME\}/$HOME}"
        [[ -n "${!name:-}" ]] || export "$name=$value"
    done < "$file"
}
_read_local_env "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/local.env"

# --- Source tree --------------------------------------------------------------
# AOSP_ROOT is the directory that gets mounted into the container; the tree is below it. It has
# no default: the source takes 150-200 GB, which must not land on the wrong disk unnoticed.
# Scripts that need the tree call require_source; the others (the VM, the notebook) run without.
export AOSP_BRANCH="${AOSP_BRANCH:-lineage-24.0}"
export AOSP_ROOT="${AOSP_ROOT:-}"
if [[ -z "$AOSP_ROOT" && -n "${AOSP_SRC:-}" ]]; then AOSP_ROOT="${AOSP_SRC%/*}"; fi
export AOSP_SRC="${AOSP_SRC:-${AOSP_ROOT:+$AOSP_ROOT/$AOSP_BRANCH}}"
# Where earlier versions of these scripts parked the kernel source. Only used to move it
# back into the tree if it is still there (kernel_source_restore_dir below).
export KERNEL_STASH="${KERNEL_STASH:-${AOSP_ROOT:+$AOSP_ROOT/kernel-virt-virtio.src}}"

# --- Fast disk: build output, ccache, container home, logs, VM disks -----------
export AOSP_WORK="${AOSP_WORK:-$HOME/aosp}"
# Build output directory on the host. container.sh also mounts it at $AOSP_SRC/out, and the
# build uses that default, relative "out": Android 17's build executor (siso) cannot load its
# configuration when OUT_DIR is an absolute path, so OUT_DIR must stay unset.
export AOSP_OUT="${AOSP_OUT:-$AOSP_WORK/out}"
# The Lenovo Tab P11 LTE's unpacked stock firmware (scripts/tab-firmware.sh) and the dump that
# device/arm64_tablet/J606L/extract-files.py reads. Under $AOSP_WORK, so the container sees it at
# the same path; container.sh passes it on.
export AOSP_TAB="${AOSP_TAB:-$AOSP_WORK/tab}"
# Free space on that disk, in GiB, below which a Claude Code session is told that it is time to
# clean up (scripts/disk-usage.py --hook, .claude/skills/cleanup/SKILL.md). A notebook build
# rewrites 27.5 GiB of files.
export AOSP_FREE_WARN_GIB="${AOSP_FREE_WARN_GIB:-40}"

# --- Build ------------------------------------------------------------------
export AOSP_IMAGE="${AOSP_IMAGE:-aosp-build:ubuntu24.04}"
# Devices:  virtio_x86_64      the QEMU VM                      (comes with the source tree)
#           virtio_x86_64_car  the QEMU VM, Android Automotive  (device/vm/, this project)
#           tm1709             the notebook                     (device/x86_64_pc/, this project)
#           tm1709_car         the notebook, Android Automotive (device/x86_64_pc/, this project)
#           J606L              the Lenovo Tab P11 LTE           (device/arm64_tablet/, this project;
#                              LineageOS product only, kernel built inline)
#           J606L_car          the Lenovo Tab P11 LTE, Android Automotive (device/arm64_tablet/,
#                              this project; LineageOS product, kernel built inline)
# The folders of this project are named by machine, not by maker (until 2026-12-15 they were
# device/local, device/xiaomi and device/lenovo); device/shared holds what several machines'
# products use.
export AOSP_DEVICE="${AOSP_DEVICE:-virtio_x86_64}"
export AOSP_VARIANT="${AOSP_VARIANT:-userdebug}"

# VM disks, sockets and logs. Each variant of the VM device has its own directory
# (virtio_x86_64_car -> vm-car), because its system and user data differ. Keep the path
# short: QEMU's socket paths must stay under 108 bytes.
if [[ -z "${VM_DIR:-}" ]]; then
    if [[ "$AOSP_DEVICE" == virtio_x86_64_* ]]; then
        VM_DIR="$AOSP_WORK/vm-${AOSP_DEVICE#virtio_x86_64_}"
    else
        VM_DIR="$AOSP_WORK/vm"
    fi
fi
export VM_DIR
# The AOSP product that build-aosp.sh builds. For the VM it is this project's own product
# (device/vm/products/aosp_vm_x86_64.mk): LineageOS's aosp_virtio_x86_64 plus the settings
# an AOSP product needs to build in the LineageOS tree.
if [[ -z "${AOSP_PRODUCT:-}" ]]; then
    if [[ "$AOSP_DEVICE" == virtio_x86_64 ]]; then
        AOSP_PRODUCT=aosp_vm_x86_64
    else
        AOSP_PRODUCT="aosp_$AOSP_DEVICE"
    fi
fi
export AOSP_PRODUCT
if [[ -n "${AOSP_IN_CONTAINER:-}" ]]; then
    unset OUT_DIR OUT_DIR_COMMON_BASE
    export PRODUCT_OUT_DIR="$AOSP_SRC/out/target/product/$AOSP_DEVICE"
else
    export PRODUCT_OUT_DIR="$AOSP_OUT/target/product/$AOSP_DEVICE"
fi

# For everything that reads or changes the source tree. An empty AOSP_SRC would turn
# "$AOSP_SRC/device" into "/device".
require_source() {
    local v
    [[ -n "$AOSP_SRC" ]] || die "AOSP_ROOT is not set: the folder for the Android source tree (150-200 GB).
       Copy local.env.example to local.env in $(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd) and name it there."
    for v in AOSP_ROOT AOSP_SRC AOSP_WORK AOSP_OUT; do
        [[ "${!v}" == /* ]] || die "$v must be an absolute path, not '${!v}'"
        [[ "${!v}" != *[[:space:]]* ]] || die "$v must not contain a space, Android does not build there: '${!v}'"
    done
}

require_container() {
    [[ -n "${AOSP_IN_CONTAINER:-}" ]] || die "run this inside the build container: scripts/container.sh scripts/$(basename "$0")"
    require_source
}

# The device makefiles build the kernel from source whenever kernel/virt/virtio/Makefile
# exists, and only lineage_* products can do that. For an AOSP product the Makefile is
# therefore renamed (hidden), which makes the makefiles take the prebuilt kernel. The
# directory itself must stay: the build runs `repo manifest -r`, which fails when a project
# directory is missing. (Earlier versions of these scripts moved the whole directory to
# $KERNEL_STASH; kernel_source_restore_dir undoes that.)
kernel_source_restore_dir() {
    if [[ -d "$KERNEL_STASH" && ! -e "$AOSP_SRC/kernel/virt/virtio" ]]; then
        echo "=== moving the kernel source back from $KERNEL_STASH ==="
        mkdir -p "$AOSP_SRC/kernel/virt"
        mv "$KERNEL_STASH" "$AOSP_SRC/kernel/virt/virtio"
    fi
}

kernel_source_show() {
    require_source
    local k="$AOSP_SRC/kernel/virt/virtio"
    kernel_source_restore_dir
    if [[ -f "$k/Makefile.parked" && ! -e "$k/Makefile" ]]; then
        echo "=== kernel source: restoring Makefile ==="
        mv "$k/Makefile.parked" "$k/Makefile"
    fi
}

kernel_source_hide() {
    require_source
    local k="$AOSP_SRC/kernel/virt/virtio"
    kernel_source_restore_dir
    if [[ -f "$k/Makefile" ]]; then
        echo "=== kernel source: hiding Makefile (renamed to Makefile.parked) ==="
        mv "$k/Makefile" "$k/Makefile.parked"
    fi
}

# Configuration kept in this project is copied into the source tree before a build, so the
# project stays the place where it is edited: every folder device/<machine>/<name> of it, that
# is every device configuration (device/vm/virtio_x86_64_car, device/x86_64_pc/tm1709, ...),
# the VM's product (device/vm/products) and the parts that several machines' products use
# (device/shared/products). All of them are installed each time, because they build on each
# other: tm1709_car includes tm1709, the VM's and the notebook's car products inherit
# device/shared/products/aosp_car.mk, and every car product takes its overlays and apps.
# device/shared/apps is not among them: install_project_apps (below) copies it, and only with
# the APK files. Devices that come with the source tree (virtio_x86_64) are not touched.
#
# Except the folders in OWN_DEVICE_ONLY: they are in the tree only while their own device is
# built, and taken out of it for every other one. Soong reads every Android.bp of the tree
# for every product and resolves each module's dependencies even in a namespace the product
# does not use; the tablet's amplifier links "audio.primary.bengal", a name the QTI audio HAL
# takes from the board platform, so the notebook's analysis stopped at "depends on undefined
# module" (2026-11-29). The folder's own copy here is the only one that matters. Its
# vendor folder (OWN_DEVICE_VENDOR, Lenovo's files from tab-extract.sh) stays, but
# gets a ".find-ignore" for every other device, which makes the build's finder skip it:
# its Android.bp imports the device folder's namespace, which is then gone.
# A folder's own device is its name, and its car variant (<name>_car) as well: the tablet's car
# product (device/arm64_tablet/J606L_car) is built on the tablet's folder and its vendor files.
OWN_DEVICE_ONLY=(device/arm64_tablet/J606L device/arm64_tablet/J606L_car)
# The vendor folder of such a folder, where it has one. LineageOS's extract tools name it by
# maker (vendor/<maker>/<device>), and this project's folders are named by machine.
declare -gA OWN_DEVICE_VENDOR=([device/arm64_tablet/J606L]=vendor/lenovo/J606L)
install_project_device() {
    require_source
    local project d rel o own_only vendor
    project="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    for d in "$project"/device/*/*; do
        [[ -d "$d" ]] || continue
        rel="${d#"$project"/}"
        [[ "$rel" != device/shared/apps ]] || continue   # install_project_apps' folder
        own_only=""
        for o in "${OWN_DEVICE_ONLY[@]}"; do [[ "$rel" == "$o" ]] && own_only=1; done
        vendor=""
        if [[ -n "${OWN_DEVICE_VENDOR[$rel]:-}" ]]; then
            vendor="${AOSP_SRC:?}/${OWN_DEVICE_VENDOR[$rel]}"
        fi
        if [[ -n "$own_only" && "${rel##*/}" != "$AOSP_DEVICE" && "${rel##*/}_car" != "$AOSP_DEVICE" ]]; then
            if [[ -e "${AOSP_SRC:?}/$rel" ]]; then
                local for_devices="AOSP_DEVICE=${rel##*/}"
                [[ -d "$project/${rel}_car" ]] && for_devices+=" and ${rel##*/}_car"
                echo "=== taking $rel out of the source tree (it is built only for $for_devices) ==="
                rm -rf "${AOSP_SRC:?}/$rel"
            fi
            if [[ -n "$vendor" && -d "$vendor" && ! -e "$vendor/.find-ignore" ]]; then
                echo "=== hiding ${OWN_DEVICE_VENDOR[$rel]} from the build (.find-ignore) ==="
                : > "$vendor/.find-ignore"
            fi
            continue
        fi
        if [[ -n "$vendor" && -e "$vendor/.find-ignore" ]]; then
            echo "=== ${OWN_DEVICE_VENDOR[$rel]} visible to the build again ==="
            rm -f "$vendor/.find-ignore"
        fi
        echo "=== installing $rel from the project into the source tree ==="
        mkdir -p "$AOSP_SRC/$rel"
        rsync -a --delete "$d"/ "$AOSP_SRC/$rel"/
    done
}

# Apps that go into the Android Automotive images but belong neither to this project nor to
# the source tree: microG and Google Maps. Their module definitions are in this project
# (device/shared/apps/google), the APK files are whatever the user downloaded to
# $AOSP_WORK/apps (a directory that the container sees, because it mounts $AOSP_WORK):
#
#   apps/microg/com.google.android.gms-<number>.apk        microG Services
#   apps/microg/com.android.vending-<number>.apk           microG Companion
#   apps/googlemaps/com.google.android.apps.maps_*.apk     Google Maps, a build with x86_64
#
# With all three there, the directory is installed into the source tree together with the
# files (under the fixed names that its Android.bp uses; the newest of each, by version
# sort) and with microG's native libraries unpacked. With one missing it is removed from the
# tree, and aosp_car.mk, which tests for it, builds the products without these apps.
#
# The text-to-speech engine is independent of them: install_project_speech, below.
install_project_apps() {
    require_source
    install_project_speech
    local project src dst apps gms vending maps
    project="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    src="$project/device/shared/apps/google"
    dst="$AOSP_SRC/device/shared/apps/google"
    apps="$AOSP_WORK/apps"

    # microG publishes a second build of each file for Huawei devices ("-hw"); not that one.
    # "|| true": find fails when the directory is missing, and the callers stop on errors.
    gms="$(find "$apps/microg" -maxdepth 1 -name 'com.google.android.gms-*.apk' ! -name '*-hw.apk' 2>/dev/null | sort -V | tail -n 1 || true)"
    vending="$(find "$apps/microg" -maxdepth 1 -name 'com.android.vending-*.apk' ! -name '*-hw.apk' 2>/dev/null | sort -V | tail -n 1 || true)"
    maps="$(find "$apps/googlemaps" -maxdepth 1 -name 'com.google.android.apps.maps_*.apk' 2>/dev/null | sort -V | tail -n 1 || true)"

    if [[ -z "$gms" || -z "$vending" || -z "$maps" ]]; then
        echo "=== microG and Google Maps: not all three APK files are in $apps; building without them ==="
        rm -rf "$dst"
        return 0
    fi

    echo "=== installing microG and Google Maps into the source tree ==="
    echo "    ${gms##*/}"
    echo "    ${vending##*/}"
    echo "    ${maps##*/}"
    mkdir -p "$dst"
    rsync -a --delete --exclude='/*.apk' --exclude='/microg-lib/' "$src"/ "$dst"/
    # rsync keeps the files' times and copies only what differs, so an unchanged APK costs
    # nothing here and nothing in the build.
    rsync -a "$gms" "$dst/MicrogServices.apk"
    rsync -a "$vending" "$dst/MicrogCompanion.apk"
    rsync -a "$maps" "$dst/GoogleMaps.apk"

    # microG's native libraries (see Android.bp), unpacked again when its APK changed: x86_64
    # for the car products, arm64 (the APK's arm64-v8a) for the tablet. The marker names the
    # APK and the folders, so a tree unpacked for x86_64 alone is unpacked again once.
    local marker="${gms##*/} x86_64 arm64"
    if [[ ! -f "$dst/microg-lib/.unpacked" || "$dst/MicrogServices.apk" -nt "$dst/microg-lib/.unpacked" \
          || "$(cat "$dst/microg-lib/.unpacked")" != "$marker" ]]; then
        rm -rf "$dst/microg-lib"
        mkdir -p "$dst/microg-lib/x86_64" "$dst/microg-lib/arm64"
        unzip -q -o -j "$dst/MicrogServices.apk" 'lib/x86_64/*.so' -d "$dst/microg-lib/x86_64"
        unzip -q -o -j "$dst/MicrogServices.apk" 'lib/arm64-v8a/*.so' -d "$dst/microg-lib/arm64"
        # unzip gives the files the times stored in the APK; make them new for the build.
        find "$dst/microg-lib" -type f -name '*.so' -exec touch {} +
        echo "$marker" > "$dst/microg-lib/.unpacked"
        echo "    native libraries of microG: $(find "$dst/microg-lib/x86_64" -name '*.so' | wc -l) x86_64, $(find "$dst/microg-lib/arm64" -name '*.so' | wc -l) arm64 unpacked"
    fi
}

# Google's text-to-speech engine, for the Android Automotive images (its modules:
# device/shared/apps/googletts). Google Play delivers the app in several files that belong
# together: with files of two versions Android would leave the app out at every boot, without a
# word on the screen. scripts/speech-files.sh fetches them, checks version and signature, and
# writes SHA256SUMS; the build stops unless each file is in that list and matches.
#
#   apps/googletts/{base,split_config.x86_64,split_config.hdpi,split_config.en}.apk, SHA256SUMS
#
# With one missing the modules leave the tree and the products are built without the engine.
install_project_speech() {
    require_source
    local project src dst apps f sum
    local files=(base.apk split_config.x86_64.apk split_config.hdpi.apk split_config.en.apk)
    project="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    src="$project/device/shared/apps/googletts"
    dst="$AOSP_SRC/device/shared/apps/googletts"
    apps="$AOSP_WORK/apps/googletts"
    for f in "${files[@]}" SHA256SUMS; do
        if [[ ! -f "$apps/$f" ]]; then
            echo "=== text-to-speech engine: no $apps/$f; building without it ==="
            rm -rf "$dst"
            return 0
        fi
    done
    for f in "${files[@]}"; do
        # "sha256sum --check" says nothing about a file that the list does not name
        sum="$(awk -v f="$f" '{ n = $2; sub(/^\*/, "", n); sub(/^\.\//, "", n) } n == f { print $1; exit }' "$apps/SHA256SUMS")"
        if [[ -z "$sum" || "$(sha256sum "$apps/$f" | cut -d' ' -f1)" != "$sum" ]]; then
            echo "ERROR: $apps/$f is not in SHA256SUMS there, or does not match it (scripts/speech-files.sh)" >&2
            return 1
        fi
    done
    echo "=== installing Google's text-to-speech engine into the source tree ==="
    mkdir -p "$dst"
    rsync -a --delete --exclude='/*.apk' "$src"/ "$dst"/
    for f in "${files[@]}"; do rsync -a "$apps/$f" "$dst/$f"; done
}

# Changes of this project to the source tree itself: patches/<path of the repository in
# the tree>/<name>.patch, each with its reason written at its top. build-aosp.sh applies
# them, sync.sh takes them out again so that repo finds the tree as it left it. Both can be
# run any number of times.
#
# A copy of every patch that is in the tree is kept in $AOSP_SRC/.project-patches. That
# is what makes changes to a patch safe: a patch file that was edited or removed here is
# first taken out of the tree in the version that went in, then the current one goes in.
_patch_store() { echo "$AOSP_SRC/.project-patches"; }

_patches_take_out() {      # $1 = "all", or "stale": only those changed or removed in the project
    local project store s rel repo
    project="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    store="$(_patch_store)"
    [[ -d "$store" ]] || return 0
    while IFS= read -r s; do
        [[ -n "$s" ]] || continue
        rel="${s#"$store"/}"
        repo="$AOSP_SRC/${rel%/*}"
        if [[ "$1" == stale ]] && cmp -s "$s" "$project/patches/$rel"; then
            continue
        fi
        if git -C "$repo" apply --reverse --check "$s" 2>/dev/null; then
            git -C "$repo" apply --reverse "$s"
            echo "=== patch taken out of the source tree: $rel ==="
        else
            echo "=== patch $rel was recorded as applied but is not in the source tree any more ==="
        fi
        rm -f "$s"
    done < <(find "$store" -name '*.patch' | sort -r)
}

apply_project_patches() {
    require_source
    local project store p rel repo
    project="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    store="$(_patch_store)"
    _patches_take_out stale
    while IFS= read -r p; do
        [[ -n "$p" ]] || continue
        rel="${p#"$project"/patches/}"
        repo="$AOSP_SRC/${rel%/*}"
        if [[ -f "$store/$rel" ]]; then
            echo "=== patch already in the source tree: $rel ==="
            continue
        fi
        if git -C "$repo" apply --check "$p" 2>/dev/null; then
            git -C "$repo" apply "$p"
            echo "=== patch applied to the source tree: $rel ==="
        elif git -C "$repo" apply --reverse --check "$p" 2>/dev/null; then
            # In the tree without a record: applied by a version of this script that kept none.
            echo "=== patch already in the source tree: $rel ==="
        else
            die "patches/$rel does not apply to ${rel%/*} (the source changed?): git -C $repo apply --check $p"
        fi
        mkdir -p "$store/${rel%/*}"
        cp "$p" "$store/$rel"
    done < <(find "$project/patches" -name '*.patch' 2>/dev/null | sort)
}

revert_project_patches() {
    require_source
    local project p rel repo
    project="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    _patches_take_out all
    # And any that is in the tree without a record (the record was lost, or the patch was
    # put in by hand).
    while IFS= read -r p; do
        [[ -n "$p" ]] || continue
        rel="${p#"$project"/patches/}"
        repo="$AOSP_SRC/${rel%/*}"
        if git -C "$repo" apply --reverse --check "$p" 2>/dev/null; then
            git -C "$repo" apply --reverse "$p"
            echo "=== patch taken out of the source tree: $rel ==="
        fi
    done < <(find "$project/patches" -name '*.patch' 2>/dev/null | sort -r)
}
