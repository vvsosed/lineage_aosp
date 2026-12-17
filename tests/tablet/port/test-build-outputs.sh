#!/usr/bin/env bash
# Task 4: checks of a lineage_J606L build output (the brief's Step 2 and Step 3).
#   test-build-outputs.sh [PRODUCT_OUT]     default $AOSP_OUT/target/product/J606L
# Reads only. One line per failed check; "failures: N" at the end, exit N.
set -u
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
require_source
P="${1:-$AOSP_OUT/target/product/J606L}"
V="$AOSP_SRC/vendor/lenovo/J606L/prebuilt"
H=$AOSP_OUT/host/linux-x86/bin
# The lenovo-tab project (the stock restore of 2026-11-28) beside this repository.
tools="${LENOVO_TAB_TOOLS:-$(dirname "$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)")/lenovo-tab/tools}"
limit=6438256640
fails=0
fail() { echo "FAIL $*"; fails=$((fails+1)); }
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT

# 1. The files of the Interfaces block.
for f in boot.img dtbo.img vbmeta.img vbmeta_system.img recovery.img super_empty.img; do
    [[ -s "$P/$f" ]] || fail "missing $f"
done
zips=("$P"/lineage-24.0-*-UNOFFICIAL-J606L.zip)
[[ -s "${zips[0]}" ]] || fail "missing lineage-24.0-*-UNOFFICIAL-J606L.zip"

# 2. The build's VINTF check.
[[ "$(tail -1 "$P/obj/PACKAGING/check_vintf_all_intermediates/check_vintf_compatible.log" 2>/dev/null)" == COMPATIBLE ]] \
    || fail "check_vintf_compatible.log does not end with COMPATIBLE"

# 3. boot.img: header 2, no permissive SELinux, LZ4 ramdisk that the kernel can unpack,
#    and the stock-derived dtb, which has msm-id 444.
info="$(python3 -I "$tools/bootimg_info.py" "$P/boot.img" 2>&1)"
grep -q '^header_version: *2$' <<<"$info" || fail "boot.img header is not version 2"
grep -q 'selinux=permissive' <<<"$info" && fail "boot.img command line has selinux=permissive"
python3 -I - "$P/boot.img" "$t" <<'EOF' || fail "boot.img: cannot read the ramdisk or the dtb"
import struct, sys
b = open(sys.argv[1], 'rb').read()
ks, ka, rs, ra, ss, sa, tags, page, ver = struct.unpack_from('<9I', b, 8)
rdo, = struct.unpack_from('<I', b, 1632); dsz, = struct.unpack_from('<I', b, 1648)
pg = lambda n: (n + page - 1) // page * page
r = page + pg(ks)
open(sys.argv[2] + '/ramdisk-magic', 'w').write(b[r:r + 4].hex())
d = r + pg(rs) + pg(ss) + pg(rdo)
dtb = b[d:d + dsz]; open(sys.argv[2] + '/boot-dtb.bin', 'wb').write(dtb)
o = n = 0
while o < len(dtb):
    m, sz = struct.unpack_from('>II', dtb, o); assert m == 0xd00dfeed
    open(f'{sys.argv[2]}/{n}.dtb', 'wb').write(dtb[o:o + sz]); o += sz; n += 1
EOF
[[ "$(cat "$t/ramdisk-magic" 2>/dev/null)" == 02214c18 ]] || fail "boot.img ramdisk is not LZ4 legacy"
grep -q '^CONFIG_RD_LZ4=y$' "$P/obj/KERNEL_OBJ/.config" 2>/dev/null || fail "the kernel has no CONFIG_RD_LZ4"
cmp -s "$t/boot-dtb.bin" <(cat "$V"/dtb/*.dtb) || fail "boot.img dtb differs from the prebuilt dtb"
found=0
for f in "$t"/*.dtb; do [[ " $(fdtget -t u "$f" / qcom,msm-id 2>/dev/null) " == *" 444 "* ]] && found=1; done
(( found )) || fail "no DTB in boot.img with msm-id 444"

# 4. dtbo.img: the prebuilt's entries, among them the J606L's.
python3 -I - "$P/dtbo.img" "$t" <<'EOF' || fail "dtbo.img is not a DTBO table"
import struct, sys
d = open(sys.argv[1], 'rb').read()
magic, total, hsz, esz, cnt, eoff = struct.unpack_from('>6I', d, 0)
assert magic == 0xd7b7ab1e
open(sys.argv[2] + '/dtbo-table.bin', 'wb').write(d[:total])
for i in range(cnt):
    sz, offs = struct.unpack_from('>II', d, eoff + i * esz)
    open(f'{sys.argv[2]}/{i}.dtbo', 'wb').write(d[offs:offs + sz])
EOF
vt="$(python3 -I -c 'import struct,sys; print(struct.unpack_from(">I", open(sys.argv[1], "rb").read(), 4)[0])' "$V/dtbo.img")"
cmp -s "$t/dtbo-table.bin" <(head -c "$vt" "$V/dtbo.img") || fail "dtbo.img differs from the prebuilt dtbo"
found=0
for f in "$t"/*.dtbo; do
    [[ "$(fdtget "$f" / model 2>/dev/null)" == "Lenovo P11 LTE PVT" \
       && "$(fdtget -t u "$f" / qcom,msm-id 2>/dev/null)" == "417 65536 444 65536" \
       && "$(fdtget -t u "$f" / qcom,board-id 2>/dev/null)" == "34 3" ]] && found=1
done
(( found )) || fail "no dtbo entry 'Lenovo P11 LTE PVT' with msm-id 417/444 and board-id 34/3"

# 5. vbmeta: flags 3 (verity and verification off, as the install flashes it), vbmeta_system chained.
vb="$("$H/avbtool" info_image --image "$P/vbmeta.img" 2>&1)"
grep -q -E '^Flags: +3$' <<<"$vb" || fail "vbmeta.img flags are not 3"
grep -A1 'Chain Partition descriptor' <<<"$vb" | grep -q 'vbmeta_system' || fail "vbmeta.img does not chain vbmeta_system"

# 6. The four logical partitions fit one slot's group of the tablet's super.
sum="$(python3 -I - "$P" <<'EOF'
import os, struct, sys
tot = 0
for n in ('system', 'system_ext', 'product', 'vendor'):
    p = f'{sys.argv[1]}/{n}.img'; h = open(p, 'rb').read(28)
    if struct.unpack_from('<I', h, 0)[0] == 0xed26ff3a:
        bs, nb = struct.unpack_from('<II', h, 12); tot += bs * nb
    else:
        tot += os.path.getsize(p)
print(tot)
EOF
)"
[[ "$sum" =~ ^[0-9]+$ ]] && (( sum <= limit )) || fail "system+system_ext+product+vendor = ${sum:-?} bytes, limit $limit"

# 7. The vendor files are the J606L's.
grep -q '^ro.product.vendor.device=J606L$' "$P/vendor/build.prop" 2>/dev/null || fail "vendor/build.prop is not J606L's"

echo "sum of the logical partitions: ${sum:-?} of $limit bytes"
echo "failures: $fails"
exit "$fails"
