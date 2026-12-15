#!/usr/bin/env bash
# Unpack the Lenovo Tab P11 LTE's stock package (TB-J606L S320435) for the build of
# lineage_J606L. Runs on the host (7z is not in the container):
#   scripts/tab-firmware.sh /path/to/TB-J606L_S320435_250303_ROW.zip
#
# Writes $AOSP_TAB/S320435/ (default ~/aosp/tab/S320435):
#   images/  the package's partition images, unchanged, with SHA256SUMS. The logical
#            partitions are the chunks super_2 (system), super_3 (system_ext), super_4
#            (product) and super_5 (vendor); NON-HLOS.bin, dspso.bin and BTFM.bin are the
#            stock modem, DSP and Bluetooth images, for the tablet's slot b at M4.
#   dump/    system.img, system_ext.img, product.img and vendor.img as hard links to those
#            chunks: the input of device/arm64_tablet/J606L/extract-files.py, which unpacks them
#            there with debugfs and then removes the links (the images stay).
#
# Only S320435 is accepted, because the build's list of Lenovo files was checked against it.
# The package is untrusted data: only the named entries are taken out, nothing in them is run,
# and every one is checked for the format it should have. A failed run leaves nothing behind.
# None of this goes into git: the files are Lenovo's.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$script_dir/env.sh"

build=TB-J606L_S320435_250303_ROW
[[ $# -eq 1 ]] || die "usage: $(basename "$0") ZIP   (the stock package $build.zip)"
zip="$1"
[[ -f "$zip" ]] || die "no such file: $zip"
[[ "$(basename "$zip")" == "$build.zip" ]] \
    || die "expected the stock package $build.zip (the build's Lenovo files are S320435's), not $(basename "$zip")"
command -v 7z >/dev/null || die "7z is needed to read the package"
[[ -n "$AOSP_TAB" ]] || die "AOSP_TAB is empty"

images=(boot.img dtbo.img recovery.img vbmeta.img vbmeta_system.img
        super_1.img super_2.img super_3.img super_4.img super_5.img
        NON-HLOS.bin dspso.bin BTFM.bin)
# chunk:partition:ext4 volume name
logical=(super_2.img:system:/ super_3.img:system_ext:system_ext
         super_4.img:product:product super_5.img:vendor:vendor)

out="$AOSP_TAB/S320435"
if [[ -f "$out/images/SHA256SUMS" ]]; then
    if (cd "$out/images" && sha256sum -c --quiet SHA256SUMS); then
        echo "=== $out is already there and matches its SHA256SUMS ==="
        exit 0
    fi
    die "$out does not match its SHA256SUMS; move it away first"
fi
[[ ! -e "$out" ]] || die "$out exists without SHA256SUMS; move it away first"

listing="$(7z l -slt -- "$zip")" || die "7z cannot read $zip"
missing=()
for n in "${images[@]}"; do
    grep -qxF "Path = $build/image/$n" <<<"$listing" || missing+=("$n")
done
(( ${#missing[@]} == 0 )) || die "$(basename "$zip") lacks ${missing[*]}"

made_tab=
[[ -d "$AOSP_TAB" ]] || made_tab=1
partial="$AOSP_TAB/.S320435.partial"
cleanup() {
    rm -rf -- "$partial"
    [[ -z "$made_tab" ]] || rmdir -- "$AOSP_TAB" 2>/dev/null || true
}
trap cleanup EXIT
mkdir -p "$partial/images" "$partial/dump"

paths=()
for n in "${images[@]}"; do paths+=("$build/image/$n"); done
echo "=== unpacking ${#images[@]} images from $(basename "$zip") ==="
7z e -y -bso0 -bsp0 -o"$partial/images" -- "$zip" "${paths[@]}" \
    || die "7z could not unpack the images"

# Check every image for its format before anything uses it.
hex_at() { od -An -tx1 -j"$2" -N"$3" -- "$1" | tr -d ' \n'; }
problems=()
img="$partial/images"
for entry in "${logical[@]}"; do
    IFS=: read -r chunk part label <<<"$entry"
    if [[ "$(hex_at "$img/$chunk" 1080 2)" != 53ef ]]; then
        problems+=("$chunk is no ext4 image ($part expected)")
    else
        got="$(dd if="$img/$chunk" bs=1 skip=1144 count=16 status=none | tr -d '\0')"
        [[ "$got" == "$label" ]] || problems+=("$chunk is the ext4 volume '$got', not '$label' ($part)")
    fi
done
[[ "$(hex_at "$img/super_1.img" 4096 4)" == 67446c61 ]] || problems+=("super_1.img has no LP metadata geometry")
for b in boot.img recovery.img; do
    [[ "$(hex_at "$img/$b" 0 8)" == 414e44524f494421 ]] || problems+=("$b is no Android boot image")
done
[[ "$(hex_at "$img/dtbo.img" 0 4)" == d7b7ab1e ]] || problems+=("dtbo.img is no DTBO image")
for v in vbmeta.img vbmeta_system.img; do
    [[ "$(hex_at "$img/$v" 0 4)" == 41564230 ]] || problems+=("$v is no vbmeta image")
done
(( ${#problems[@]} == 0 )) || die "$(printf '%s; ' "${problems[@]}")"

(cd "$img" && sha256sum -- "${images[@]}" > SHA256SUMS)
for entry in "${logical[@]}"; do
    IFS=: read -r chunk part label <<<"$entry"
    ln -- "$img/$chunk" "$partial/dump/$part.img"
done
mv -- "$partial" "$out"
trap - EXIT
echo "=== $out: $(du -sh --apparent-size "$out/images" | cut -f1) of images, dump/ ready for extract-files.py ==="
