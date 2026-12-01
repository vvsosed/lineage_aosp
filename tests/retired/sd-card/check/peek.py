#!/usr/bin/env python3
"""Read-only look at the userdata partition: filesystem signatures and how random the data is.

    peek.py DEVICE SCAN.out
"""
import sys, os, math, struct, collections

dev, scan_path = sys.argv[1], sys.argv[2]
MIB = 1 << 20
fd = os.open(dev, os.O_RDONLY)
size = os.lseek(fd, 0, os.SEEK_END)
gpt = os.pread(fd, 34 * 512, 0)
n_ent, ent_sz = struct.unpack_from("<II", gpt, 512 + 80)
parts = {}
for i in range(n_ent):
    e = gpt[1024 + i * ent_sz:1024 + (i + 1) * ent_sz]
    name = e[56:128].decode("utf-16-le").rstrip("\0")
    if name:
        first, last = struct.unpack_from("<QQ", e, 32)
        parts[name] = (first * 512, (last + 1 - first) * 512)


def entropy(b):
    c = collections.Counter(b)
    return -sum(v / len(b) * math.log2(v / len(b)) for v in c.values())


def sigs(name):
    start, length = parts[name]
    sb = os.pread(fd, 8192, start)
    ext = struct.unpack_from("<H", sb, 1024 + 0x38)[0] == 0xEF53
    f2fs = struct.unpack_from("<I", sb, 1024)[0] == 0xF2F52010
    print(f"{name}: start {start} ({start / 2**30:.3f} GiB), size {length / 2**30:.2f} GiB, "
          f"ext4 magic {ext}, f2fs magic {f2fs}, entropy of first 8 KiB {entropy(sb):.2f} bits/byte")
    print("   first 32 bytes:", sb[:32].hex(), "| at +1024:", sb[1024:1056].hex())
    return ext


for nm in ("metadata", "cache", "userdata"):
    sigs(nm)

classes = {}
with open(scan_path) as f:
    for line in f:
        if line.startswith("C "):
            _, i, cls, h, _ = line.split()
            classes[int(i)] = cls

ud_start, ud_len = parts["userdata"]
first, last = ud_start // MIB, (ud_start + ud_len) // MIB
data = [i for i in range(first, last) if classes.get(i) == "D"]
print(f"\nuserdata data chunks: {len(data)}; sampling entropy of 4 KiB blocks in 400 of them")
step = max(1, len(data) // 400)
hi = lo = mid = 0
by_gib = collections.defaultdict(lambda: [0, 0, 0])
for i in data[::step]:
    buf = os.pread(fd, MIB, i * MIB)
    for b in range(0, MIB, 4096):
        blk = buf[b:b + 4096]
        if blk.count(blk[:1]) == 4096:
            continue
        e = entropy(blk)
        k = 0 if e > 7.9 else (2 if e < 6.0 else 1)
        by_gib[i // 1024][k] += 1
        if k == 0:
            hi += 1
        elif k == 2:
            lo += 1
        else:
            mid += 1
tot = hi + mid + lo
print(f"4 KiB blocks sampled: {tot}; random-looking (>7.9 bits/byte) {hi} = {100 * hi / tot:.1f}%, "
      f"medium {mid}, structured (<6.0) {lo}")
print("per GiB of card (random / medium / structured):")
for g in sorted(by_gib):
    print(f"  {g:2d}-{g + 1:2d} GiB: {by_gib[g][0]:6d} {by_gib[g][1]:6d} {by_gib[g][2]:6d}")

# Where the data sits inside each 128 MiB step from the start of userdata.
pos = collections.Counter(((i - first) % 128) for i in data)
print("\nposition of data chunks within each 128 MiB step (MiB offset: count), top 12:")
print("  " + ", ".join(f"{k}: {v}" for k, v in pos.most_common(12)))
