#!/usr/bin/env python3
"""Read-only surface scan of a block device. Never opens the device for writing.

stdout (machine readable):
  SIZE <bytes>
  H <hex>            first 34 sectors
  T <hex>            last 34 sectors
  C <idx> <class> <hash> <ms>   one line per 1 MiB chunk; class Z=zeros F=0xff K=other constant
                                D=data E=read error
  B <offset> <length> <errno>   unreadable range
  R <dup_block> <first_block> <run_len>   run of 4 KiB blocks identical to earlier blocks
  S <json>           summary
stderr: progress
"""
import sys, os, mmap, time, hashlib, json, errno

dev = sys.argv[1]
CH = 1 << 20
BLK = 4096
SECT = 512

fd = os.open(dev, os.O_RDONLY | os.O_DIRECT)
size = os.lseek(fd, 0, os.SEEK_END)
buf = mmap.mmap(-1, CH)
mv = memoryview(buf)
out = sys.stdout


def pread(off, n):
    """Read n bytes at off into buf; returns bytes. Raises OSError."""
    done = 0
    while done < n:
        got = os.preadv(fd, [mv[done:n]], off + done)
        if got == 0:
            raise OSError(errno.ENODATA, "short read at %d" % (off + done))
        done += got
    return buf[:n]


print("SIZE", size, file=out)
print("H", pread(0, 34 * SECT).hex(), file=out)
print("T", pread(size - 34 * SECT, 34 * SECT).hex(), file=out)
out.flush()

ZERO = bytes(CH)
seen = {}            # hash64 of a non-constant 4 KiB block -> first block index
runs = []            # [dup_block, first_block, run_len]
bad = []             # [offset, length, errno]
bad_pieces = 0
classes = dict(Z=0, F=0, K=0, D=0, E=0)
slow = []
t0 = time.monotonic()
t_last, off_last = t0, 0
blake = hashlib.blake2b

nchunks = (size + CH - 1) // CH
for idx in range(nchunks):
    off = idx * CH
    n = min(CH, size - off)
    t1 = time.monotonic()
    err = False
    try:
        data = pread(off, n)
    except OSError as e:
        if e.errno in (errno.ENODEV, errno.ENOMEDIUM, errno.ENXIO):
            print("S", json.dumps(dict(aborted="device gone at %d: %s" % (off, e))), file=out)
            sys.exit(2)
        err = True
        parts = []
        if bad_pieces > 4096:
            bad.append([off, n, e.errno])
            parts.append(b"\xee" * n)
        else:
            for p in range(0, n, BLK):
                m = min(BLK, n - p)
                try:
                    parts.append(pread(off + p, m))
                except OSError as e2:
                    bad_pieces += 1
                    parts.append(b"\xee" * m)
                    if bad and bad[-1][0] + bad[-1][1] == off + p and bad[-1][2] == e2.errno:
                        bad[-1][1] += m
                    else:
                        bad.append([off + p, m, e2.errno])
        data = b"".join(parts)
    ms = (time.monotonic() - t1) * 1000.0

    if err:
        cls = "E"
    elif data == ZERO[:n]:
        cls = "Z"
    elif data.count(data[:1]) == n:
        cls = "F" if data[0] == 0xFF else "K"
    else:
        cls = "D"
    classes[cls] += 1
    print("C", idx, cls, blake(data, digest_size=16).hexdigest(), "%.1f" % ms, file=out)

    if cls in ("D", "E"):
        base = off // BLK
        for b in range(0, n, BLK):
            blk = data[b:b + BLK]
            if blk.count(blk[:1]) == len(blk):
                continue
            h = int.from_bytes(blake(blk, digest_size=8).digest(), "little")
            bi = base + b // BLK
            first = seen.get(h)
            if first is None:
                seen[h] = bi
            elif runs and runs[-1][0] + runs[-1][2] == bi and runs[-1][1] + runs[-1][2] == first:
                runs[-1][2] += 1
            elif len(runs) < 400000:
                runs.append([bi, first, 1])

    if ms > 1500:
        slow.append([idx, round(ms)])
    if idx % 256 == 255 or idx == nchunks - 1:
        now = time.monotonic()
        done = off + n
        print("%6.2f%%  %6d MiB  avg %5.1f MiB/s  now %5.1f MiB/s  errors %d  elapsed %ds" % (
            100.0 * done / size, done >> 20, (done / (now - t0)) / CH,
            ((done - off_last) / max(now - t_last, 1e-6)) / CH, len(bad), now - t0),
            file=sys.stderr, flush=True)
        t_last, off_last = now, done
        out.flush()

for b in bad:
    print("B", *b, file=out)
for r in runs:
    print("R", *r, file=out)
print("S", json.dumps(dict(size=size, chunks=nchunks, classes=classes, bad_ranges=len(bad),
                           bad_bytes=sum(b[1] for b in bad), dup_runs=len(runs),
                           unique_blocks=len(seen), slow_chunks=slow[:200],
                           seconds=round(time.monotonic() - t0, 1))), file=out)
