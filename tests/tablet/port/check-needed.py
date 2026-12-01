#!/usr/bin/env python3
# For every ELF file a blob list names, find the NEEDED libraries that are neither in the list
# nor built by the tree but are in the dump of the same partition group: those are blobs
# the list lacks. Usage: check-needed.py LIST DUMP_DIR
import os
import subprocess
import sys

lst, dump = sys.argv[1:3]


def src_of(e):
    return e.lstrip('-').split('|', 1)[0].split(';', 1)[0].split(':', 1)[0]


entries = [l.strip() for l in open(lst) if l.strip() and not l.startswith('#')]
listed = {src_of(e) for e in entries}
listed_names = {}
for s in listed:
    listed_names.setdefault(os.path.basename(s), set()).add(s)

# Libraries of the dump by name, per partition side (vendor/odm vs system/system_ext/product).
def side(p):
    return 'vendor' if p.split('/', 1)[0] in ('vendor', 'odm') else 'system'

dump_libs = {}
for part in ('vendor', 'odm', 'system', 'system_ext', 'product'):
    for d, _, files in os.walk(os.path.join(dump, part)):
        for n in files:
            if n.endswith('.so'):
                rel = os.path.relpath(os.path.join(d, n), dump)
                dump_libs.setdefault((side(rel), n), set()).add(rel)

missing = {}
for s in sorted(listed):
    p = os.path.join(dump, s)
    if os.path.islink(p) or not os.path.isfile(p):
        continue
    with open(p, 'rb') as f:
        if f.read(4) != b'\x7fELF':
            continue
    out = subprocess.run(['readelf', '-dW', p], capture_output=True, text=True).stdout
    for line in out.splitlines():
        if '(NEEDED)' in line:
            lib = line.split('[', 1)[1].rstrip(']')
            if lib in listed_names:
                continue
            where = dump_libs.get((side(s), lib))
            if where:
                missing.setdefault(lib, (set(), where))[0].add(s)
for lib, (users, where) in sorted(missing.items()):
    print(f'{lib}: in the dump at {", ".join(sorted(where))}; needed by {", ".join(sorted(users)[:3])}'
          f'{" ..." if len(users) > 3 else ""}')
print(f'{len(missing)} libraries needed by listed files, in the dump, not listed', file=sys.stderr)
