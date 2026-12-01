#!/usr/bin/env python3
"""Write the listed 1 MiB chunks of a device to stdout, in list order. Read-only."""
import sys, os
fd = os.open(sys.argv[1], os.O_RDONLY)
out = sys.stdout.buffer
for line in open(sys.argv[2]):
    idx = int(line)
    data = os.pread(fd, 1 << 20, idx << 20)
    assert len(data) == 1 << 20, "short read at chunk %d" % idx
    out.write(data)
out.flush()
