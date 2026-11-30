#!/usr/bin/env python3
#
# SPDX-FileCopyrightText: 2026 The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#
"""Make the build's prebuilt device tree blobs from the stock S320435 images.

  stock-dtb.py BOOT_IMG DTBO_IMG OUT_DIR

writes OUT_DIR/dtb/bengal-j606l.dtb and OUT_DIR/dtbo.img (OUT_DIR must not exist yet).

The kernel is built from source (kernel/lenovo/sm6115, 4.19.325), its device trees are not:
like the J606F tree, this one boots with Lenovo's own, changed in two places only.

  dtb   The DTBs of the stock boot image (header version 2, one blob of several DTBs) get a
        ramoops area, the one of the kernel source's lenovo/bengal.dtsi, so that the kernel's
        and Android's last messages survive a restart (/sys/fs/pstore). The stock kernel has
        no pstore. The area must not overlap any static reserved region; it is checked.
  dtbo  The panel's lowest backlight level, qcom,mdss-dsi-bl-min-level of
        qcom,mdss_dsi_nt36523w_boe_2k_video (the J606L's panel, as the J606F's), 1 -> 33:
        with the brightness mapping of the 4.19.325 kernel level 1 is 1/4095 of the
        backlight, a black screen; 33 is the lowest usable level the J606F's author measured.
        Changed in place, every other byte stays.

The stock blob ends with Qualcomm's RTIC record, a DTB with two root properties
(qcom,rtic-id, MP_DATA) and no nodes; it is passed on unchanged.

The images are untrusted data: every structure is checked before it is used.
"""
import os
import struct
import sys

RAMOOPS_NAME = 'ramoops@66400000'
RAMOOPS_BASE, RAMOOPS_SIZE = 0x66400000, 0x400000
RAMOOPS_PROPS = [  # in this order
    ('compatible', b'ramoops\0'),
    ('reg', struct.pack('>IIII', 0, RAMOOPS_BASE, 0, RAMOOPS_SIZE)),
    ('console-size', struct.pack('>I', 0x200000)),
    ('pmsg-size', struct.pack('>I', 0x200000)),
]
PANEL_NODE = 'qcom,mdss_dsi_nt36523w_boe_2k_video'
PANEL_PROP = 'qcom,mdss-dsi-bl-min-level'
PANEL_FROM, PANEL_TO = 1, 33

FDT_MAGIC, DTBO_MAGIC = 0xD00DFEED, 0xD7B7AB1E
BEGIN_NODE, END_NODE, PROP, NOP, END = 1, 2, 3, 4, 9


class Refused(Exception):
    pass


def align4(n):
    return (n + 3) & ~3


def fdt_header(blob, base=0):
    if len(blob) < base + 40:
        raise Refused(f'truncated FDT header at {base:#x}')
    h = struct.unpack_from('>10I', blob, base)
    if h[0] != FDT_MAGIC:
        raise Refused(f'no FDT at {base:#x}')
    keys = ('magic', 'totalsize', 'off_struct', 'off_strings', 'off_rsvmap', 'version',
            'last_comp', 'boot_cpuid', 'size_strings', 'size_struct')
    h = dict(zip(keys, h))
    if h['version'] < 17 or base + h['totalsize'] > len(blob):
        raise Refused(f'FDT at {base:#x}: version {h["version"]}, size {h["totalsize"]}')
    return h


def walk(blob, h, base=0):
    """Yield (offset of token, token, path, name, value offset, value length)."""
    def string(off):
        s = base + h['off_strings'] + off
        return blob[s:blob.index(b'\0', s)].decode()

    p = base + h['off_struct']
    end = p + h['size_struct']
    path = []
    while p < end:
        at = p
        tok, = struct.unpack_from('>I', blob, p)
        p += 4
        if tok == BEGIN_NODE:
            z = blob.index(b'\0', p)
            path.append(blob[p:z].decode())
            p = base + align4(z + 1 - base)
            yield at, tok, tuple(path), None, None, None
        elif tok == END_NODE:
            yield at, tok, tuple(path), None, None, None
            path.pop()
        elif tok == PROP:
            ln, nameoff = struct.unpack_from('>II', blob, p)
            p += 8
            yield at, tok, tuple(path), string(nameoff), p, ln
            p = base + align4(p + ln - base)
        elif tok == NOP:
            pass
        elif tok == END:
            return
        else:
            raise Refused(f'unknown FDT token {tok} at {at:#x}')
    raise Refused('FDT structure block has no end token')


def add_ramoops(dtb):
    """Return the DTB with the ramoops node as the last child of /reserved-memory."""
    h = fdt_header(dtb)
    if not h['off_rsvmap'] < h['off_struct'] < h['off_strings']:
        raise Refused('unexpected FDT block order')
    rm = ('', 'reserved-memory')
    insert_at = None
    cells = {}
    regions = []  # (node, base, size) of static regions
    for at, tok, path, name, voff, vlen in walk(dtb, h):
        if tok == BEGIN_NODE and len(path) == 3 and path[:2] == rm and path[2].startswith('ramoops'):
            raise Refused(f'the DTB already has a ramoops node: {path[2]}')
        if tok == PROP and path == rm and name in ('#address-cells', '#size-cells'):
            cells[name], = struct.unpack_from('>I', dtb, voff)
        if tok == PROP and len(path) == 3 and path[:2] == rm and name == 'reg':
            ac, sc = cells.get('#address-cells', 2), cells.get('#size-cells', 2)
            n = (ac + sc) * 4
            for o in range(voff, voff + vlen - n + 1, n):
                c = struct.unpack_from(f'>{ac + sc}I', dtb, o)
                b = int.from_bytes(b''.join(x.to_bytes(4, 'big') for x in c[:ac]), 'big')
                s = int.from_bytes(b''.join(x.to_bytes(4, 'big') for x in c[ac:]), 'big')
                regions.append((path[2], b, s))
        if tok == END_NODE and path == rm:
            insert_at = at
    if insert_at is None:
        raise Refused('the DTB has no /reserved-memory node')
    if (cells.get('#address-cells'), cells.get('#size-cells')) != (2, 2):
        raise Refused(f'/reserved-memory cells are {cells}, expected 2 and 2')
    for node, b, s in regions:
        if b < RAMOOPS_BASE + RAMOOPS_SIZE and RAMOOPS_BASE < b + s:
            raise Refused(f'the ramoops area overlaps {node} ({b:#x}+{s:#x})')

    strings = bytearray(dtb[h['off_strings']:h['off_strings'] + h['size_strings']])

    def nameoff(name):
        key = name.encode() + b'\0'
        i = 0
        while i < len(strings):  # a whole string, not the tail of another one
            z = strings.index(b'\0', i)
            if strings[i:z + 1] == key:
                return i
            i = z + 1
        strings.extend(key)
        return len(strings) - len(key)

    node = bytearray(struct.pack('>I', BEGIN_NODE))
    node += RAMOOPS_NAME.encode() + b'\0'
    node += b'\0' * (align4(len(node)) - len(node))
    for name, value in RAMOOPS_PROPS:
        node += struct.pack('>III', PROP, len(value), nameoff(name)) + value
        node += b'\0' * (align4(len(node)) - len(node))
    node += struct.pack('>I', END_NODE)

    struct_old = dtb[h['off_struct']:h['off_struct'] + h['size_struct']]
    rel = insert_at - h['off_struct']
    struct_new = struct_old[:rel] + bytes(node) + struct_old[rel:]
    head = bytearray(dtb[:h['off_struct']])
    off_strings = h['off_struct'] + len(struct_new)
    total = off_strings + len(strings)
    struct.pack_into('>I', head, 4, total)
    struct.pack_into('>I', head, 12, off_strings)
    struct.pack_into('>I', head, 32, len(strings))
    struct.pack_into('>I', head, 36, len(struct_new))
    return bytes(head) + struct_new + bytes(strings)


def has_nodes(dtb):
    h = fdt_header(dtb)
    return any(tok == BEGIN_NODE and len(path) == 2 for _, tok, path, *_ in walk(dtb, h))


def boot_dtb(boot):
    """The DTB blob of an Android boot image with header version 2."""
    if boot[:8] != b'ANDROID!':
        raise Refused('the boot image has no ANDROID! magic')
    ks, _, rs, _, ss, _, _, page, ver = struct.unpack_from('<9I', boot, 8)
    if ver != 2:
        raise Refused(f'boot image header version {ver}, expected 2')
    if page not in (2048, 4096, 16384):
        raise Refused(f'odd boot image page size {page}')
    pg = lambda n: (n + page - 1) // page * page
    recovery_dtbo_size, = struct.unpack_from('<I', boot, 1632)
    dtb_size, = struct.unpack_from('<I', boot, 1648)
    off = page + pg(ks) + pg(rs) + pg(ss) + pg(recovery_dtbo_size)
    if dtb_size == 0 or off + dtb_size > len(boot):
        raise Refused(f'no DTB in the boot image (size {dtb_size} at {off:#x})')
    return boot[off:off + dtb_size]


def split_dtbs(blob):
    out, o = [], 0
    while o < len(blob):
        h = fdt_header(blob, o)
        out.append(blob[o:o + h['totalsize']])
        o += h['totalsize']
    return out


def patch_dtbo(dtbo):
    """Return (patched image, number of overlays changed)."""
    if len(dtbo) < 32:
        raise Refused('truncated dtbo header')
    magic, total, hsize, esize, count, eoff, _, _ = struct.unpack_from('>8I', dtbo, 0)
    if magic != DTBO_MAGIC or total > len(dtbo) or esize < 16 or count == 0:
        raise Refused('no DTBO image')
    out = bytearray(dtbo)
    changed = 0
    for i in range(count):
        dt_size, dt_off = struct.unpack_from('>II', dtbo, eoff + i * esize)
        if dt_off + dt_size > total:
            raise Refused(f'dtbo entry {i} lies outside the image')
        h = fdt_header(dtbo, dt_off)
        hits = 0
        for _, tok, path, name, voff, vlen in walk(dtbo, h, dt_off):
            if tok == PROP and path and path[-1] == PANEL_NODE and name == PANEL_PROP:
                if vlen != 4:
                    raise Refused(f'dtbo entry {i}: {PANEL_PROP} has {vlen} bytes')
                v, = struct.unpack_from('>I', dtbo, voff)
                if v != PANEL_FROM:
                    raise Refused(f'dtbo entry {i}: {PANEL_NODE} {PANEL_PROP} is {v}, '
                                  f'expected the stock {PANEL_FROM}')
                struct.pack_into('>I', out, voff, PANEL_TO)
                hits += 1
        changed += hits > 0
    if changed == 0:
        raise Refused(f'no overlay has {PANEL_NODE} {PANEL_PROP}')
    return bytes(out), changed, count


def main(boot_path, dtbo_path, out_dir):
    if os.path.exists(out_dir):
        raise Refused(f'{out_dir} exists already')
    dtbs = split_dtbs(boot_dtb(open(boot_path, 'rb').read()))
    boards = [d for d in dtbs if has_nodes(d)]
    if not boards:
        raise Refused('the boot image has no DTB with nodes')
    new_dtb = b''.join(add_ramoops(d) if has_nodes(d) else d for d in dtbs)
    new_dtbo, changed, count = patch_dtbo(open(dtbo_path, 'rb').read())
    tmp = out_dir + '.tmp'
    if os.path.exists(tmp):
        raise Refused(f'{tmp} exists (an interrupted run?); remove it first')
    os.makedirs(os.path.join(tmp, 'dtb'))
    with open(os.path.join(tmp, 'dtb', 'bengal-j606l.dtb'), 'wb') as f:
        f.write(new_dtb)
    with open(os.path.join(tmp, 'dtbo.img'), 'wb') as f:
        f.write(new_dtbo)
    os.rename(tmp, out_dir)
    print(f'{len(boards)} of {len(dtbs)} DTBs with {RAMOOPS_NAME} (the rest have no nodes); '
          f'{changed} of {count} overlays with '
          f'{PANEL_PROP} {PANEL_FROM} -> {PANEL_TO}; written to {out_dir}')


if __name__ == '__main__':
    if len(sys.argv) != 4:
        sys.exit(__doc__.split('\n\n')[1])
    try:
        main(*sys.argv[1:])
    except Refused as e:
        sys.exit(f'ERROR: {e}')
