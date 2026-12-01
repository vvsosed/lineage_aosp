#!/usr/bin/env python3
"""Destructive capacity and integrity test of a block device.

    wipe_test.py write  DEVICE EXPECTED_SIZE DISK_GUID|any SEEDHEX
    wipe_test.py verify DEVICE EXPECTED_SIZE SEEDHEX

write : overwrite the WHOLE device with data that depends on the address. Every 4 KiB block
        starts with a 16-byte header (magic, absolute block number) followed by pseudo-random
        bytes derived from SEEDHEX and the 1 MiB chunk number.
verify: read everything back in random order with mixed request sizes (4-128 KiB) and compare.
        A wrong block is classified: another address's block (wrap-around), constant fill
        (dropped write), a few flipped bits (bad cells), or garbage.

stdout: W/V lines per event and a final "S <json>"; stderr: progress.
"""
import sys, os, mmap, time, hashlib, json, random, errno, struct, uuid

CH = 1 << 20
BLK = 4096
MAGIC = b"SDCHK\x00\x01\x02"
SIZES = [4096, 8192, 16384, 32768, 65536, 122880, 131072]

mode, dev, expected = sys.argv[1], sys.argv[2], int(sys.argv[3])
seed = bytes.fromhex(sys.argv[5] if mode == "write" else sys.argv[4])
buf = mmap.mmap(-1, CH)
mv = memoryview(buf)


def pattern(idx, n=CH):
    b = bytearray(hashlib.shake_256(seed + struct.pack("<Q", idx)).digest(CH))
    base = idx * (CH // BLK)
    for k in range(CH // BLK):
        b[k * BLK:k * BLK + 16] = MAGIC + struct.pack("<Q", base + k)
    return bytes(b[:n])


fd0 = os.open(dev, os.O_RDONLY)
size = os.lseek(fd0, 0, os.SEEK_END)
assert size == expected, "device size %d is not the expected %d" % (size, expected)
nchunks = (size + CH - 1) // CH
assert size % BLK == 0

if mode == "write":
    want_guid = sys.argv[4]
    if want_guid != "any":
        hdr = os.pread(fd0, 512, 512)
        assert hdr[:8] == b"EFI PART", "no GPT on the device; refusing"
        guid = str(uuid.UUID(bytes_le=hdr[56:72]))
        assert guid.lower() == want_guid.lower(), "disk GUID %s is not the expected %s" % (guid, want_guid)
    os.close(fd0)
    fd = os.open(dev, os.O_WRONLY | os.O_DIRECT)
    errors, slow = [], []
    t0 = time.monotonic()
    t_last, done_last = t0, 0
    worst = 0.0
    for idx in range(nchunks):
        off = idx * CH
        n = min(CH, size - off)
        buf[:n] = pattern(idx, n)
        t1 = time.monotonic()
        try:
            done = 0
            while done < n:
                put = os.pwritev(fd, [mv[done:n]], off + done)
                if put <= 0:
                    raise OSError(errno.EIO, "short write")
                done += put
        except OSError as e:
            errors.append([idx, e.errno])
            print("W", idx, "error", e.errno, flush=True)
            if e.errno in (errno.ENODEV, errno.ENOMEDIUM, errno.ENXIO, errno.EROFS) or len(errors) > 64:
                print("S", json.dumps(dict(aborted="write stopped at chunk %d: %s" % (idx, e),
                                           errors=len(errors))), flush=True)
                sys.exit(2)
        ms = (time.monotonic() - t1) * 1000
        worst = max(worst, ms)
        if ms > 3000:
            slow.append([idx, round(ms)])
        if idx % 256 == 255 or idx == nchunks - 1:
            now = time.monotonic()
            d = off + n
            print("write %6.2f%%  %6d MiB  avg %5.2f MiB/s  now %5.2f MiB/s  errors %d  slowest MiB %.0f ms  elapsed %ds" % (
                100.0 * d / size, d >> 20, d / (now - t0) / CH, (d - done_last) / max(now - t_last, 1e-6) / CH,
                len(errors), worst, now - t0), file=sys.stderr, flush=True)
            print("W", idx, "speed", "%.2f" % ((d - done_last) / max(now - t_last, 1e-6) / CH), flush=True)
            t_last, done_last, worst = now, d, 0.0
    os.fsync(fd)
    os.close(fd)
    print("S", json.dumps(dict(phase="write", chunks=nchunks, write_errors=len(errors), errors=errors[:20],
                               slow_chunks=slow[:50], seconds=round(time.monotonic() - t0, 1))), flush=True)
    sys.exit(1 if errors else 0)

assert mode == "verify"
os.close(fd0)
fd = os.open(dev, os.O_RDONLY | os.O_DIRECT)
rnd = random.Random(int.from_bytes(seed[:8], "little"))


def read_chunk(idx, mixed=True):
    off = idx * CH
    n = min(CH, size - off)
    done = 0
    while done < n:
        step = min(rnd.choice(SIZES) if mixed else n, n - done)
        got = os.preadv(fd, [mv[done:done + step]], off + done)
        if got <= 0:
            raise OSError(errno.ENODATA, "short read")
        done += got
    return buf[:n]


order = list(range(nchunks))
rnd.shuffle(order)
stats = dict(ok=0, bad_chunks=0, read_errors=0, transient=0, bad_blocks=0, alias_blocks=0,
             constant_blocks=0, bitflip_blocks=0, garbage_blocks=0, flipped_bits=0)
alias_sources = {}
bad_list = []
t0 = time.monotonic()
t_last = t0
for k, idx in enumerate(order):
    want = pattern(idx, min(CH, size - idx * CH))
    try:
        data = read_chunk(idx)
    except OSError as e:
        if e.errno in (errno.ENODEV, errno.ENOMEDIUM, errno.ENXIO):
            print("S", json.dumps(dict(aborted="device gone: %s" % e, done=k, **stats)), flush=True)
            sys.exit(2)
        stats["read_errors"] += 1
        print("V", idx, "read-error", e.errno, flush=True)
        continue
    if data == want:
        stats["ok"] += 1
    else:
        # Is the wrong data stored, or was only this read wrong?
        again = None
        for mixed in (True, False):
            try:
                again = read_chunk(idx, mixed)
            except OSError:
                again = None
            if again == want:
                break
        if again == want:
            stats["transient"] += 1
            kind = "transient-read"
        else:
            stats["bad_chunks"] += 1
            kind = "stored-wrong"
        if len(bad_list) < 200:
            bad_list.append(idx)
        detail = dict(alias=0, constant=0, bitflip=0, garbage=0, bits=0)
        first_src = None
        base = idx * (CH // BLK)
        for b in range(0, len(want), BLK):
            g, w = data[b:b + BLK], want[b:b + BLK]
            if g == w:
                continue
            stats["bad_blocks"] += 1
            if g[:8] == MAGIC and g[8:16] != w[8:16]:
                src = struct.unpack("<Q", g[8:16])[0]
                detail["alias"] += 1
                stats["alias_blocks"] += 1
                if first_src is None:
                    first_src = src
                d = (base + b // BLK) - src
                alias_sources[d] = alias_sources.get(d, 0) + 1
            elif g.count(g[:1]) == len(g):
                detail["constant"] += 1
                stats["constant_blocks"] += 1
            else:
                bits = (int.from_bytes(g, "little") ^ int.from_bytes(w, "little")).bit_count()
                if bits <= 64:
                    detail["bitflip"] += 1
                    detail["bits"] += bits
                    stats["bitflip_blocks"] += 1
                    stats["flipped_bits"] += bits
                else:
                    detail["garbage"] += 1
                    stats["garbage_blocks"] += 1
        print("V", idx, kind, json.dumps(detail), "first_alias_source_block", first_src,
              "head", data[:24].hex(), flush=True)
    if k % 256 == 255 or k == nchunks - 1:
        now = time.monotonic()
        print("verify %6.2f%%  %6d MiB  avg %5.2f MiB/s  now %5.2f MiB/s  bad chunks %d  transient %d  read errors %d  elapsed %ds" % (
            100.0 * (k + 1) / nchunks, k + 1, (k + 1) / (now - t0), 256 / max(now - t_last, 1e-6),
            stats["bad_chunks"], stats["transient"], stats["read_errors"], now - t0), file=sys.stderr, flush=True)
        t_last = now

top_alias = sorted(alias_sources.items(), key=lambda kv: -kv[1])[:10]
print("S", json.dumps(dict(phase="verify", chunks=nchunks, **stats,
                           lowest_bad_chunks=sorted(bad_list)[:20],
                           alias_distance_blocks=[[d, c] for d, c in top_alias],
                           seconds=round(time.monotonic() - t0, 1))), flush=True)
sys.exit(0 if stats["ok"] == nchunks else 1)
