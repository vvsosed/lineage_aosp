#!/usr/bin/env python3
"""Reversible capacity probe for a block device.

    stamp.py probe   DEVICE SAVEFILE EXPECTED_SIZE [STEP_MIB]
    stamp.py restore DEVICE SAVEFILE

probe: inside the partition named "userdata" (nothing else is touched) take one 4 KiB block
every STEP_MIB (default 8) plus the partition's last block; save all of them to SAVEFILE,
write a unique stamp to each, read every stamp back in random order, write the saved blocks
back and check that they are back. A card with less real capacity than it reports cannot hold
all stamps: they come back as old data, as constant fill, or as another block's stamp.

restore: write the blocks from SAVEFILE back (for a probe that was interrupted).
"""
import sys, os, mmap, json, struct, hashlib, random, time, errno

BLK = 4096
mode, dev, save_path = sys.argv[1], sys.argv[2], sys.argv[3]
buf = mmap.mmap(-1, BLK)
mv = memoryview(buf)


def pread(fd, pos):
    done = 0
    while done < BLK:
        got = os.preadv(fd, [mv[done:BLK]], pos + done)
        if got <= 0:
            raise OSError(errno.ENODATA, "short read at %d" % pos)
        done += got
    return buf[:BLK]


def pwrite(fd, pos, data):
    assert len(data) == BLK and pos % BLK == 0
    buf[:BLK] = data
    done = 0
    while done < BLK:
        put = os.pwritev(fd, [mv[done:BLK]], pos + done)
        if put <= 0:
            raise OSError(errno.EIO, "short write at %d" % pos)
        done += put


def load(path):
    with open(path, "rb") as f:
        n = struct.unpack("<Q", f.read(8))[0]
        meta = json.loads(f.read(n))
        blocks = {pos: f.read(BLK) for pos in meta["positions"]}
    assert all(len(b) == BLK for b in blocks.values()), "save file is truncated"
    return meta, blocks


def restore(fdw, fdr, blocks):
    failed = []
    for pos, data in blocks.items():
        try:
            pwrite(fdw, pos, data)
        except OSError as e:
            failed.append((pos, "write errno %d" % e.errno))
    os.fsync(fdw)
    back = 0
    for pos, data in blocks.items():
        try:
            if pread(fdr, pos) == data:
                back += 1
            else:
                failed.append((pos, "differs after restore"))
        except OSError as e:
            failed.append((pos, "read errno %d" % e.errno))
    return back, failed


fdr = os.open(dev, os.O_RDONLY | os.O_DIRECT)
size = os.lseek(fdr, 0, os.SEEK_END)

if mode == "restore":
    meta, blocks = load(save_path)
    assert meta["size"] == size, "device size differs from the saved probe"
    fdw = os.open(dev, os.O_WRONLY | os.O_DIRECT | os.O_SYNC)
    back, failed = restore(fdw, fdr, blocks)
    print(json.dumps(dict(restored=back, of=len(blocks), failed=failed[:20])))
    sys.exit(1 if failed else 0)

assert mode == "probe"
expected = int(sys.argv[4])
step = (int(sys.argv[5]) if len(sys.argv) > 5 else 8) << 20
assert size == expected, "device size %d is not the expected %d" % (size, expected)

# Find userdata in the primary GPT; refuse anything unexpected.
fdb = os.open(dev, os.O_RDONLY)
gpt = os.pread(fdb, 34 * 512, 0)
os.close(fdb)
assert gpt[512:520] == b"EFI PART", "no GPT"
n_ent, ent_sz = struct.unpack_from("<II", gpt, 512 + 80)
ud = None
for i in range(n_ent):
    e = gpt[1024 + i * ent_sz:1024 + (i + 1) * ent_sz]
    if e[56:128].decode("utf-16-le").rstrip("\0") == "userdata":
        first, last = struct.unpack_from("<QQ", e, 32)
        ud = (first * 512, (last + 1) * 512)
assert ud, "no userdata partition"
ud_start, ud_end = ud
assert ud_start % BLK == 0 and ud_start >= 4 << 30 and ud_end <= size - 33 * 512, "unexpected userdata bounds"

positions = list(range(ud_start, ud_end - BLK + 1, step))
last_blk = (ud_end - BLK) // BLK * BLK
if last_blk not in positions:
    positions.append(last_blk)
assert all(ud_start <= p and p + BLK <= ud_end and p % BLK == 0 for p in positions)
print("userdata %d..%d (%.2f GiB), %d probe blocks every %d MiB, last at %d (%.3f GiB of %.3f)" % (
    ud_start, ud_end, (ud_end - ud_start) / 2**30, len(positions), step >> 20,
    positions[-1], positions[-1] / 2**30, size / 2**30), flush=True)

# 1. Save the originals before anything is written.
orig = {p: pread(fdr, p) for p in positions}
meta = json.dumps(dict(device=dev, size=size, positions=positions, time=time.time())).encode()
with open(save_path, "wb") as f:
    f.write(struct.pack("<Q", len(meta)) + meta)
    for p in positions:
        f.write(orig[p])
    f.flush()
    os.fsync(f.fileno())
if len(sys.argv) > 6:
    os.chown(save_path, int(sys.argv[6]), int(sys.argv[6]))
check_meta, check_blocks = load(save_path)
assert check_blocks == orig, "save file does not read back"
print("saved %d original blocks to %s" % (len(orig), save_path), flush=True)

nonce = os.urandom(16)
stamp = {p: hashlib.shake_256(nonce + struct.pack("<Q", p)).digest(BLK) for p in positions}
by_content = {v: p for p, v in stamp.items()}

fdw = os.open(dev, os.O_WRONLY | os.O_DIRECT | os.O_SYNC)
result = dict(blocks=len(positions), write_errors=[], ok=0, old_data=[], other_stamp=[], constant=[],
              garbage=[], read_errors=[])
t0 = time.monotonic()
try:
    # 2. Stamp, lowest address first.
    for p in positions:
        try:
            pwrite(fdw, p, stamp[p])
        except OSError as e:
            result["write_errors"].append([p, e.errno])
    os.fsync(fdw)
    result["write_seconds"] = round(time.monotonic() - t0, 1)
    # 3. Read every stamp back, in random order, only after all are written.
    order = positions[:]
    random.Random(7).shuffle(order)
    for p in order:
        try:
            got = pread(fdr, p)
        except OSError as e:
            result["read_errors"].append([p, e.errno])
            continue
        if got == stamp[p]:
            result["ok"] += 1
        elif got == orig[p]:
            result["old_data"].append(p)
        elif got in by_content:
            result["other_stamp"].append([p, by_content[got]])
        elif got.count(got[:1]) == BLK:
            result["constant"].append([p, got[0]])
        else:
            result["garbage"].append(p)
finally:
    # 4. Put the originals back, whatever happened.
    back, failed = restore(fdw, fdr, orig)
    result["restored"] = back
    result["restore_failed"] = failed[:20]
    result["restore_failed_count"] = len(failed)

for k in ("old_data", "other_stamp", "constant", "garbage", "read_errors", "write_errors"):
    result[k + "_count"] = len(result[k])
    result[k] = result[k][:10]
result["first_bad_gib"] = None
print("RESULT", json.dumps(result), flush=True)
