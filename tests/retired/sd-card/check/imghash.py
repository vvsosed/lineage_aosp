#!/usr/bin/env python3
"""Per-1-MiB hashes of an image file, in the same format as scan.py's C lines."""
import sys, hashlib

CH = 1 << 20
ZERO = bytes(CH)
with open(sys.argv[1], "rb", buffering=0) as f:
    idx = 0
    while True:
        data = f.read(CH)
        if not data:
            break
        n = len(data)
        if data == ZERO[:n]:
            cls = "Z"
        elif data.count(data[:1]) == n:
            cls = "F" if data[0] == 0xFF else "K"
        else:
            cls = "D"
        print("C", idx, cls, hashlib.blake2b(data, digest_size=16).hexdigest(), "0")
        idx += 1
