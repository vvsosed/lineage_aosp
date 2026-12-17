#!/usr/bin/env bash
# Configure a copy of the tree's FFmpeg for x86_64 Android with VA-API, the same options as
# LineageOS's aarch64 configuration (configure-android) plus VA-API and without nasm.
# Usage: ff-configure.sh SRC_COPY WORKDIR
set -euo pipefail
src=$1; work=$2; shift 2
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
require_source
S=$AOSP_SRC
O=$AOSP_OUT/soong/.intermediates
TC=$S/prebuilts/clang/host/linux-x86/clang-r584948b/bin
sysroot=$work/sysroot
api=37
mkdir -p "$work/pc" "$work/vainc/va"
# libva's generated headers next to its sources, as the libva module exports them.
command cp -f "$O/external/libva/libva_gen_headers/gen/va/va_version.h" "$O/external/libva/libva_gen_headers/gen/va/va_drm.h" "$work/vainc/va/"
vadir=$(dirname "$(ls $O/external/libva/libva/android_vendor_x86_64_*_shared/libva.so | head -1)")
cat > "$work/pc/libva.pc" <<PC
Name: libva
Description: libva
Version: 1.22.0
Cflags: -I$S/external/libva -I$work/vainc
Libs: -L$vadir -lva
PC
cat > "$work/pc/libva-drm.pc" <<PC
Name: libva-drm
Description: libva-drm (part of libva on Android)
Version: 1.22.0
Requires: libva
Cflags: -I$S/external/libva/va/drm
Libs:
PC
cat > "$work/pc/dav1d.pc" <<PC
Name: dav1d
Description: dav1d headers only, for the configuration
Version: 1.5.0
Cflags: -I$S/external/libdav1d/include
Libs: -L$work/stub -ldav1d
PC
# A stub libdav1d.so so that configure's link test of dav1d_version passes; the build links
# the tree's static libdav1d.
mkdir -p "$work/stub"
echo 'const char *dav1d_version(void){return "";} unsigned dav1d_version_api(void){return 0x10500;}' > "$work/stub/d.c"
$TC/clang --target=x86_64-linux-android$api --sysroot=$sysroot -shared -fPIC -o "$work/stub/libdav1d.so" "$work/stub/d.c"
cd "$src"
PKG_CONFIG_LIBDIR=$work/pc PKG_CONFIG_PATH= ./configure \
  --arch=x86_64 --cpu=sandybridge --enable-cross-compile --target-os=android \
  --cc="$TC/clang --target=x86_64-linux-android$api" \
  --cxx="$TC/clang++ --target=x86_64-linux-android$api" \
  --ar=$TC/llvm-ar --nm=$TC/llvm-nm --ranlib=$TC/llvm-ranlib --strip=$TC/llvm-strip \
  --sysroot=$sysroot --pkg-config=pkg-config \
  --disable-avdevice --disable-debug --disable-doc --disable-filters --disable-programs \
  --disable-static --enable-shared \
  --disable-x86asm --enable-vaapi --enable-libdav1d --disable-vulkan --disable-libdrm \
  --disable-v4l2-m2m \
  --disable-encoder=av1_vaapi,h264_vaapi,hevc_vaapi,mjpeg_vaapi,mpeg2_vaapi,vp8_vaapi,vp9_vaapi "$@"
