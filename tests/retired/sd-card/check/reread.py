#!/usr/bin/env python3
"""Second, random-order pass over a block device, compared with the hashes of the first pass.
Read-only. Every 1 MiB chunk is read with a random mix of request sizes (4-128 KiB), in a
random chunk order, and its hash must equal the one scan.py recorded.

    reread.py DEVICE SCAN.out [SEED]

stdout:
  M <idx> <try> <bad 4KiB blocks> <first bad block offset in chunk> <hash>    mismatch
  X <idx> <hex of first 64 bytes of the first bad block: expected not known, this is what was read>
  S <json>
"""
import sys, os, mmap, time, hashlib, json, random, errno

dev, scan_path = sys.argv[1], sys.argv[2]
seed = int(sys.argv[3]) if len(sys.argv) > 3 else 1
CH = 1 << 20
SIZES = [4096, 8192, 16384, 32768, 65536, 122880, 131072]

want = {}
with open(scan_path) as f:
    for line in f:
        if line.startswith("C "):
            _, i, cls, h, _ = line.split()
            want[int(i)] = (cls, h)

fd = os.open(dev, os.O_RDONLY | os.O_DIRECT)
size = os.lseek(fd, 0, os.SEEK_END)
buf = mmap.mmap(-1, CH)
mv = memoryview(buf)
rnd = random.Random(seed)
blake = hashlib.blake2b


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


order = sorted(want)
rnd.shuffle(order)
mismatch, errors, transient, persistent = 0, 0, 0, 0
t0 = time.monotonic()
t_last = t0
for k, idx in enumerate(order):
    cls, h = want[idx]
    try:
        data = read_chunk(idx)
    except OSError as e:
        if e.errno in (errno.ENODEV, errno.ENOMEDIUM, errno.ENXIO):
            print("S", json.dumps(dict(aborted="device gone: %s" % e, done=k)))
            sys.exit(2)
        errors += 1
        print("M", idx, 0, "read-error", e.errno, "-", flush=True)
        continue
    got = blake(data, digest_size=16).hexdigest()
    if got != h:
        mismatch += 1
        first = data
        print("M", idx, 0, "?", "?", got, flush=True)
        print("X", idx, data[:64].hex(), flush=True)
        # Read it three more times: once the same way, twice in one piece.
        again = []
        for attempt, mixed in ((1, True), (2, False), (3, False)):
            try:
                d2 = read_chunk(idx, mixed)
            except OSError as e:
                again.append("error")
                continue
            h2 = blake(d2, digest_size=16).hexdigest()
            again.append("same-as-pass1" if h2 == h else ("same-as-bad" if h2 == got else "third-value"))
            if h2 == h:
                # Now the good data is known: count the 4 KiB blocks that were wrong.
                badblk = [b for b in range(0, len(d2), 4096) if d2[b:b + 4096] != first[b:b + 4096]]
                print("M", idx, attempt, len(badblk), badblk[0] if badblk else -1,
                      "runs:" + ",".join(str(b // 4096) for b in badblk[:64]), flush=True)
                break
        print("M", idx, "retries", " ".join(again), flush=True)
        if "same-as-pass1" in again:
            transient += 1
        else:
            persistent += 1
    if k % 512 == 511 or k == len(order) - 1:
        now = time.monotonic()
        print("%6.2f%%  %6d chunks  avg %5.1f MiB/s  now %5.1f MiB/s  mismatches %d  errors %d  elapsed %ds" % (
            100.0 * (k + 1) / len(order), k + 1, (k + 1) / (now - t0), 512 / max(now - t_last, 1e-6),
            mismatch, errors, now - t0), file=sys.stderr, flush=True)
        t_last = now

print("S", json.dumps(dict(chunks=len(order), mismatches=mismatch, transient=transient,
                           persistent=persistent, read_errors=errors,
                           seconds=round(time.monotonic() - t0, 1))))
