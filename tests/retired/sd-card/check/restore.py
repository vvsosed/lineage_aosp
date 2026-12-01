#!/usr/bin/env python3
"""Put a card back to the state recorded by scan.py, from the source image plus the saved
chunks that differed from it.

    restore.py DEVICE EXPECTED_SIZE IMAGE BACKUPDIR [--ff]

BACKUPDIR holds card-pass1.hashes (class and hash of every 1 MiB chunk of the card),
image-tm1709.hashes, card-diff.idx and card-diff.bin.

Chunks that held data are written from IMAGE (when the card matched it) or from card-diff.bin;
chunks that were all zeros are written as zeros; chunks that were all 0xFF (never written) are
left alone unless --ff is given. Every written chunk is then read back and its hash compared
with the recorded one.
"""
import sys, os, mmap, time, hashlib, json, errno

CH = 1 << 20
dev, expected, image, bdir = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
write_ff = "--ff" in sys.argv[5:]

card = {}
with open(os.path.join(bdir, "card-pass1.hashes")) as f:
    for line in f:
        if line.startswith("C "):
            _, i, cls, h, _ = line.split()
            card[int(i)] = (cls, h)
img = {}
with open(os.path.join(bdir, "image-tm1709.hashes")) as f:
    for line in f:
        _, i, cls, h, _ = line.split()
        img[int(i)] = h
diff_pos = {int(x): k for k, x in enumerate(open(os.path.join(bdir, "card-diff.idx")))}

fd0 = os.open(dev, os.O_RDONLY)
size = os.lseek(fd0, 0, os.SEEK_END)
os.close(fd0)
assert size == expected, "device size %d is not the expected %d" % (size, expected)
assert len(card) == (size + CH - 1) // CH and size % CH == 0, "hash list does not cover the device"

fi = os.open(image, os.O_RDONLY)
fb = os.open(os.path.join(bdir, "card-diff.bin"), os.O_RDONLY)
blake = lambda d: hashlib.blake2b(d, digest_size=16).hexdigest()


def source(idx):
    cls, h = card[idx]
    if cls == "Z":
        return bytes(CH)
    if cls == "F":
        return b"\xff" * CH if write_ff else None
    assert cls == "D", "chunk %d has class %s" % (idx, cls)
    if idx in diff_pos:
        data = os.pread(fb, CH, diff_pos[idx] * CH)
    else:
        assert img.get(idx) == h, "chunk %d is in neither the image nor the backup" % idx
        data = os.pread(fi, CH, idx * CH)
    assert len(data) == CH and blake(data) == h, "source for chunk %d does not match its recorded hash" % idx
    return data


# Check every source before the first write.
todo = []
for idx in sorted(card):
    if card[idx][0] != "F" or write_ff:
        todo.append(idx)
for idx in todo:
    if card[idx][0] == "D":
        source(idx)
print("sources verified: %d chunks to write (%d data, %d zeros, %d 0xFF)" % (
    len(todo), sum(card[i][0] == "D" for i in todo), sum(card[i][0] == "Z" for i in todo),
    sum(card[i][0] == "F" for i in todo)), flush=True)

buf = mmap.mmap(-1, CH)
mv = memoryview(buf)
fd = os.open(dev, os.O_RDWR | os.O_DIRECT)
t0 = time.monotonic()
errors = []
# Chunk 0 (the partition table) goes last, so a half-restored card is not taken for a good one.
order = [i for i in todo if i != 0] + ([0] if 0 in todo else [])
for k, idx in enumerate(order):
    buf[:CH] = source(idx)
    try:
        done = 0
        while done < CH:
            put = os.pwritev(fd, [mv[done:CH]], idx * CH + done)
            if put <= 0:
                raise OSError(errno.EIO, "short write")
            done += put
    except OSError as e:
        errors.append([idx, e.errno])
        if len(errors) > 16:
            break
    if k % 256 == 255 or k == len(order) - 1:
        now = time.monotonic()
        print("restore %6.2f%%  %6d chunks  avg %5.2f MiB/s  errors %d  elapsed %ds" % (
            100.0 * (k + 1) / len(order), k + 1, (k + 1) / (now - t0), len(errors), now - t0),
            file=sys.stderr, flush=True)
os.fsync(fd)
t1 = time.monotonic()

bad = []
for k, idx in enumerate(order):
    done = 0
    try:
        while done < CH:
            got = os.preadv(fd, [mv[done:CH]], idx * CH + done)
            if got <= 0:
                raise OSError(errno.ENODATA, "short read")
            done += got
        if blake(buf[:CH]) != card[idx][1]:
            bad.append(idx)
    except OSError as e:
        bad.append(idx)
    if k % 1024 == 1023 or k == len(order) - 1:
        print("check   %6.2f%%  wrong %d  elapsed %ds" % (100.0 * (k + 1) / len(order), len(bad),
                                                          time.monotonic() - t1), file=sys.stderr, flush=True)
print("S", json.dumps(dict(written=len(order), write_errors=errors[:20], wrong_after_restore=bad[:20],
                           wrong_count=len(bad), write_seconds=round(t1 - t0, 1),
                           check_seconds=round(time.monotonic() - t1, 1))), flush=True)
sys.exit(0 if not errors and not bad else 1)
