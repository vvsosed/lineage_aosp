#!/usr/bin/env bash
# Tests for device/arm64_tablet/J606L/stock-dtb.py, with the host's dtc as the judge.
set -u
repo="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/env.sh"
img=$AOSP_TAB/S320435/images
t="$(mktemp -d)"
tool=(python3 -I "$repo/device/arm64_tablet/J606L/stock-dtb.py")
fails=0
fail() { echo "FAIL $*"; fails=$((fails+1)); }

# Split a concatenation of DTBs into files dir/N.dtb; prints the count.
split_dtbs() {
    python3 -I - "$1" "$2" <<'EOF'
import struct, sys
b = open(sys.argv[1], 'rb').read(); o = n = 0
while o < len(b):
    magic, size = struct.unpack_from('>II', b, o)
    assert magic == 0xd00dfeed, hex(o)
    open(f'{sys.argv[2]}/{n}.dtb', 'wb').write(b[o:o + size]); o += size; n += 1
print(n)
EOF
}

# 1. The stock images give a dtb with the ramoops node in every DTB and nothing else changed,
#    and a dtbo whose only change is the panel's minimum backlight, 1 -> 33.
"${tool[@]}" "$img/boot.img" "$img/dtbo.img" "$t/out" > "$t/run1.txt" 2>&1 || fail "stock run: $(tail -1 "$t/run1.txt")"
python3 -I - "$img/boot.img" "$t/stock.dtb" <<'EOF'
import struct, sys
b = open(sys.argv[1], 'rb').read()
ks, ka, rs, ra, ss, sa, tags, page, ver = struct.unpack_from('<9I', b, 8)
assert ver == 2
pg = lambda n: (n + page - 1) // page * page
recov_size, = struct.unpack_from('<I', b, 1632)
dtb_size, = struct.unpack_from('<I', b, 1648)
off = page + pg(ks) + pg(rs) + pg(ss) + pg(recov_size)
open(sys.argv[2], 'wb').write(b[off:off + dtb_size])
EOF
mkdir -p "$t/s" "$t/a"
ns="$(split_dtbs "$t/stock.dtb" "$t/s")"
dtbs=("$t"/out/dtb/*.dtb)
[[ ${#dtbs[@]} -eq 1 ]] || fail "expected one dtb file in out/dtb, got ${#dtbs[@]}"
na="$(split_dtbs "${dtbs[0]}" "$t/a")"
[[ "$ns" == "$na" && "$ns" -gt 0 ]] || fail "DTB count: stock $ns, adjusted $na"
nr=0 nk=0
for ((i = 0; i < ns; i++)); do
    dtc -q -I dtb -O dts "$t/s/$i.dtb" > "$t/s/$i.dts"
    dtc -q -I dtb -O dts "$t/a/$i.dtb" > "$t/a/$i.dts"
    added="$(diff "$t/s/$i.dts" "$t/a/$i.dts" | grep '^>' | grep -v '^>[[:space:]]*$' | tr -s ' \t' ' ')"
    removed="$(diff "$t/s/$i.dts" "$t/a/$i.dts" | grep -c '^<')"
    want='> ramoops@66400000 {
> compatible = "ramoops";
> reg = <0x00 0x66400000 0x00 0x400000>;
> console-size = <0x200000>;
> pmsg-size = <0x200000>;
> };'
    if grep -q 'reserved-memory {' "$t/s/$i.dts"; then
        [[ "$added" == "$want" && "$removed" == 0 ]] || fail "DTB $i: diff to stock is not the ramoops node: removed $removed, added: $added"
        nr=$((nr + 1))
    else  # Qualcomm's RTIC record: no nodes, must stay byte-identical
        cmp -s "$t/s/$i.dtb" "$t/a/$i.dtb" || fail "DTB $i (no reserved-memory) was changed"
        nk=$((nk + 1))
    fi
done
[[ $nr -gt 0 ]] || fail "no DTB got the ramoops node"
cmp -l "$img/dtbo.img" "$t/out/dtbo.img" > "$t/dtbo.cmp"
nbytes="$(wc -l < "$t/dtbo.cmp")"
bad="$(awk '!($2 == 1 && $3 == 41)' "$t/dtbo.cmp" | wc -l)"   # cmp prints octal: 1 -> 041 (33)
[[ "$nbytes" -gt 0 && "$bad" == 0 ]] || fail "dtbo: $nbytes bytes differ, $bad of them not 1 -> 33"
echo "case 1: $nr of $ns DTBs with ramoops, $nk kept, $nbytes dtbo bytes 1 -> 33; $(tail -1 "$t/run1.txt")"

# 2. Run again on its own output: the ramoops node is already there and the backlight is no
#    longer 1, so it must refuse and write nothing.
python3 -I - "$img/boot.img" "${dtbs[0]}" "$t/boot2.img" <<'EOF'
import struct, sys
b = bytearray(open(sys.argv[1], 'rb').read()); d = open(sys.argv[2], 'rb').read()
ks, ka, rs, ra, ss, sa, tags, page, ver = struct.unpack_from('<9I', b, 8)
pg = lambda n: (n + page - 1) // page * page
recov_size, = struct.unpack_from('<I', b, 1632)
off = page + pg(ks) + pg(rs) + pg(ss) + pg(recov_size)
struct.pack_into('<I', b, 1648, len(d))
b = b[:off] + d + b'\0' * (pg(len(d)) - len(d))
open(sys.argv[3], 'wb').write(b)
EOF
"${tool[@]}" "$t/boot2.img" "$img/dtbo.img" "$t/out2" > "$t/run2.txt" 2>&1 && fail "accepted a dtb that has ramoops already"
grep -q -i ramoops "$t/run2.txt" || fail "case 2 message does not name ramoops: $(tail -1 "$t/run2.txt")"
"${tool[@]}" "$img/boot.img" "$t/out/dtbo.img" "$t/out3" > "$t/run3.txt" 2>&1 && fail "accepted a dtbo whose backlight is not 1"
grep -q 'bl-min-level' "$t/run3.txt" || fail "case 3 message does not name the property: $(tail -1 "$t/run3.txt")"
"${tool[@]}" "$img/vbmeta.img" "$img/dtbo.img" "$t/out4" > "$t/run4.txt" 2>&1 && fail "accepted vbmeta.img as a boot image"
for o in out2 out3 out4; do [[ ! -e "$t/$o" ]] || fail "$o was written by a refused run"; done
echo "cases 2-4: $(tail -1 "$t/run2.txt") | $(tail -1 "$t/run3.txt") | $(tail -1 "$t/run4.txt")"

rm -rf "$t"
echo "failures: $fails"
exit $fails
