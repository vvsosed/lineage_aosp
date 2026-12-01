#!/usr/bin/env python3
"""Analyse scan.py output against the per-MiB hashes of the source image.

    analyze.py SCAN.out IMAGE.hash
"""
import sys, json, struct, zlib, uuid, statistics

MIB = 1 << 20
scan_path, img_path = sys.argv[1], sys.argv[2]

size = None
head = tail = None
chunks = {}
bad, runs, summary = [], [], None
with open(scan_path) as f:
    for line in f:
        t, _, rest = line.rstrip("\n").partition(" ")
        if t == "C":
            i, cls, h, ms = rest.split()
            chunks[int(i)] = (cls, h, float(ms))
        elif t == "SIZE":
            size = int(rest)
        elif t == "H":
            head = bytes.fromhex(rest)
        elif t == "T":
            tail = bytes.fromhex(rest)
        elif t == "B":
            bad.append([int(x) for x in rest.split()])
        elif t == "R":
            runs.append([int(x) for x in rest.split()])
        elif t == "S":
            summary = json.loads(rest)

img = {}
with open(img_path) as f:
    for line in f:
        _, i, cls, h, _ = line.split()
        img[int(i)] = (cls, h)

print(f"device size       : {size} bytes = {size / 1e9:.2f} GB = {size / 2**30:.2f} GiB, {size // 512} sectors")
print(f"chunks read       : {len(chunks)} of {(size + MIB - 1) // MIB}")
if summary:
    print(f"scan summary      : {json.dumps({k: v for k, v in summary.items() if k != 'slow_chunks'})}")

# ---- GPT -----------------------------------------------------------------------
def gpt_header(sector, name):
    sig, rev, hsize, hcrc, _, my, alt, first, last, guid, elba, n, esz, ecrc = struct.unpack_from(
        "<8sIIIIQQQQ16sQIII", sector)
    ok_sig = sig == b"EFI PART"
    raw = bytearray(sector[:hsize]) if ok_sig and hsize <= 512 else bytearray()
    if raw:
        raw[16:20] = b"\0\0\0\0"
    ok_crc = bool(raw) and zlib.crc32(bytes(raw)) & 0xFFFFFFFF == hcrc
    print(f"{name}: signature {'ok' if ok_sig else 'BAD'}, header crc {'ok' if ok_crc else 'BAD'}, "
          f"my_lba {my}, alternate_lba {alt}, last_usable {last}, entries at {elba}, n {n}")
    return dict(ok=ok_sig and ok_crc, my=my, alt=alt, last=last, elba=elba, n=n, esz=esz, ecrc=ecrc)

last_lba = size // 512 - 1
print("\n== Partition table ==")
p = gpt_header(head[512:1024], "primary GPT")
entries_p = head[1024:1024 + 32 * 512]
p_ok = p["ok"] and zlib.crc32(entries_p[:p["n"] * p["esz"]]) & 0xFFFFFFFF == p["ecrc"]
b = gpt_header(tail[33 * 512:34 * 512], "backup GPT (last sector of the card)")
entries_b = tail[512:33 * 512]
b_ok = b["ok"] and zlib.crc32(entries_b[:b["n"] * b["esz"]]) & 0xFFFFFFFF == b["ecrc"]
print(f"primary entries crc {'ok' if p_ok else 'BAD'}; backup entries crc {'ok' if b_ok else 'BAD'}; "
      f"entries identical: {entries_p == entries_b}")
print(f"backup is at the card's last sector: {b['my'] == last_lba} (my_lba {b['my']}, last sector {last_lba}); "
      f"primary points to it: {p['alt'] == last_lba}")

parts = []
for i in range(p["n"]):
    e = entries_p[i * p["esz"]:(i + 1) * p["esz"]]
    if e[:16] == bytes(16):
        continue
    first, last = struct.unpack_from("<QQ", e, 32)
    name = e[56:128].decode("utf-16-le").rstrip("\0")
    parts.append((name, first * 512, (last - first + 1) * 512))

def region_of(off):
    for name, start, length in parts:
        if start <= off < start + length:
            return name
    return "(gap/table)"

# ---- Image comparison ------------------------------------------------------------
print("\n== First %d MiB against the source image ==" % len(img))
diff_by = {}
same = 0
for i, (icls, ih) in img.items():
    c = chunks.get(i)
    if c is None:
        continue
    if c[1] == ih:
        same += 1
    else:
        diff_by.setdefault(region_of(i * MIB), []).append(i)
print(f"identical: {same} MiB; different: {sum(len(v) for v in diff_by.values())} MiB")
for name, lst in diff_by.items():
    was_data = sum(1 for i in lst if img[i][0] == "D")
    print(f"  {name:12s}: {len(lst):5d} MiB differ ({was_data} of them hold data in the image); "
          f"chunks {lst[:12]}{' ...' if len(lst) > 12 else ''}")

# ---- Content map -------------------------------------------------------------------
print("\n== What the card holds, by partition ==")
print(f"{'partition':12s} {'start MiB':>9s} {'size MiB':>9s} {'data':>7s} {'zeros':>7s} {'0xFF':>7s} {'const':>6s} {'error':>6s}")
for name, start, length in parts:
    cnt = dict(Z=0, F=0, K=0, D=0, E=0)
    for i in range(start // MIB, (start + length + MIB - 1) // MIB):
        if i in chunks:
            cnt[chunks[i][0]] += 1
    print(f"{name:12s} {start // MIB:9d} {length // MIB:9d} {cnt['D']:7d} {cnt['Z']:7d} {cnt['F']:7d} {cnt['K']:6d} {cnt['E']:6d}")

ud = [x for x in parts if x[0] == "userdata"]
if ud:
    _, start, length = ud[0]
    print("\nuserdata in 1 GiB steps (MiB with data / zeros / 0xFF):")
    gi = start
    while gi < start + length:
        end = min(gi + (1 << 30), start + length)
        cnt = dict(Z=0, F=0, K=0, D=0, E=0)
        for i in range(gi // MIB, (end + MIB - 1) // MIB):
            if i in chunks:
                cnt[chunks[i][0]] += 1
        print(f"  {gi / 2**30:6.2f}-{end / 2**30:6.2f} GiB: data {cnt['D']:5d}  zeros {cnt['Z']:5d}  0xFF {cnt['F']:5d}  const {cnt['K']:3d}  errors {cnt['E']}")
        gi = end

# ---- Errors and speed ---------------------------------------------------------------
print("\n== Read errors ==")
print(f"unreadable ranges: {len(bad)}, bytes: {sum(x[1] for x in bad)}")
for off, length, en in bad[:40]:
    print(f"  offset {off} ({off / 2**30:.3f} GiB, {region_of(off)}), length {length}, errno {en}")

print("\n== Read speed ==")
ms = [chunks[i][2] for i in sorted(chunks)]
print(f"per MiB: median {statistics.median(ms):.1f} ms, mean {statistics.mean(ms):.1f} ms, "
      f"p99 {sorted(ms)[int(len(ms) * 0.99)]:.1f} ms, max {max(ms):.0f} ms "
      f"-> {1000 / statistics.mean(ms):.1f} MiB/s average")
med = statistics.median(ms)
slow = [(i, chunks[i][2]) for i in sorted(chunks) if chunks[i][2] > 5 * med]
print(f"chunks slower than 5x the median: {len(slow)}")
for i, t in sorted(slow, key=lambda x: -x[1])[:15]:
    print(f"  MiB {i} ({region_of(i * MIB)}): {t:.0f} ms")
print("by 2 GiB region (MiB/s):", " ".join(
    f"{1000 * len(seg) / sum(seg):.1f}" for seg in (ms[k:k + 2048] for k in range(0, len(ms), 2048))))

# ---- Duplicates (address wrap-around) -----------------------------------------------
print("\n== Repeated 4 KiB blocks (wrap-around check) ==")
img_blocks = len(img) * 256
tot = sum(r[2] for r in runs)
print(f"runs: {len(runs)}, blocks: {tot}")
beyond = [r for r in runs if r[0] >= img_blocks]
print(f"runs whose repeat lies beyond the image area (in userdata): {len(beyond)}, blocks {sum(r[2] for r in beyond)}")
long_runs = sorted(runs, key=lambda r: -r[2])[:15]
for dup, first, n in long_runs:
    print(f"  {n * 4:8d} KiB at {dup * 4096 / 2**30:8.4f} GiB ({region_of(dup * 4096)}) repeats "
          f"{first * 4096 / 2**30:8.4f} GiB ({region_of(first * 4096)}), distance {(dup - first) * 4096 / 2**20:.2f} MiB")
if beyond:
    print("largest in userdata:")
    for dup, first, n in sorted(beyond, key=lambda r: -r[2])[:15]:
        print(f"  {n * 4:8d} KiB at {dup * 4096 / 2**30:8.4f} GiB repeats {first * 4096 / 2**30:8.4f} GiB "
              f"({region_of(first * 4096)}), distance {(dup - first) * 4096 / 2**20:.2f} MiB")
