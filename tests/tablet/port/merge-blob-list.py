#!/usr/bin/env python3
# Make device/arm64_tablet/J606L/proprietary-files.txt: the J606F's list without its kernel module
# section, plus the Pro1-X's radio sections; keep the entries whose file is in the S320435 dump.
# Usage: merge-blob-list.py J606F_LIST PRO1X_LIST DUMP_DIR OUT_LIST REPORT
import os
import re
import sys

j606f_path, pro1x_path, dump, out_path, report_path = sys.argv[1:6]
DROP_SECTIONS = {'Kernel modules (stock S320383, kernel precompilado)'}
TAKE_FROM_PRO1X = ['CNE', 'DPM', 'IMS', 'RIL']
# Sections whose heading the J606F wrote in Spanish, in English.
RENAME = {
    'Stock S320383 (extra)': 'Stock (extra)',
}


def sections(path):
    """[(heading, [lines])] in file order; lines before the first heading are dropped."""
    out, cur = [], None
    for line in open(path):
        line = line.rstrip('\n')
        if line.startswith('## '):
            continue
        if line.startswith('# '):
            if cur is not None and not cur[1] and out and out[-1][1] == []:
                pass
            cur = (line[2:].strip(), [])
            out.append(cur)
        elif cur is not None and line.strip():
            cur[1].append(line.strip())
    # The J606F's Adreno heading runs over two comment lines: merge empty headings into
    # the next one.
    merged = []
    for h, ls in out:
        if merged and not merged[-1][1]:
            merged[-1] = (merged[-1][0] + ' ' + h, ls)
        else:
            merged.append((h, ls))
    return merged


def src_of(entry):
    e = entry.lstrip('-')
    e = e.split('|', 1)[0]
    e = e.split(';', 1)[0]
    return e.split(':', 1)[0]


def exists(src):
    return os.path.lexists(os.path.join(dump, src))


report = []
result = []
seen = set()
for h, lines in sections(j606f_path):
    if h in DROP_SECTIONS:
        report.append(f'dropped section "{h}" ({len(lines)} entries): kernel built from source')
        continue
    if h.startswith('Graphics (Adreno)'):
        h = 'Graphics (Adreno)'
    h = RENAME.get(h, h)
    kept = []
    for e in lines:
        if e.startswith('#'):
            continue
        s = src_of(e)
        if not exists(s):
            report.append(f'dropped (not in S320435) [{h}] {e}')
            continue
        if s in seen:
            report.append(f'duplicate [{h}] {e}')
            continue
        seen.add(s)
        kept.append(e)
    result.append((h, kept))

pro1x = dict(sections(pro1x_path))
# Entries of sections both trees have, which the J606F (a Wi-Fi model) left out and the
# Pro1-X keeps for its radio: the data call library that imsdatadaemon, ssgtzd and the
# RIL's QMI HAL load, and the QTI permission lists Pro1-X ships beside it.
ADD_FROM_PRO1X_SHARED = {'QMI': ['system/etc/permissions/privapp-permissions-qti.xml',
                                 'system/etc/sysconfig/qti_whitelist.xml',
                                 'vendor/lib/libdsi_netctrl.so',
                                 'vendor/lib64/libdsi_netctrl.so']}
for h, kept in result:
    for e in ADD_FROM_PRO1X_SHARED.get(h, []):
        assert e in pro1x[h], (h, e)
        if exists(src_of(e)) and src_of(e) not in seen:
            seen.add(src_of(e))
            kept.append(e)
            report.append(f'added from Pro1-X [{h}] {e}')
    kept.sort()
for h in TAKE_FROM_PRO1X:
    kept = []
    for e in pro1x[h]:
        if e.startswith('#'):
            continue
        s = src_of(e)
        if not exists(s):
            report.append(f'dropped (not in S320435) [Pro1-X {h}] {e}')
            continue
        if s in seen:
            report.append(f'already listed [Pro1-X {h}] {e}')
            continue
        seen.add(s)
        kept.append(e)
    report.append(f'added from Pro1-X: {h}, {len(kept)} of {len(pro1x[h])} entries')
    result.append((h, kept))

result.sort(key=lambda hl: hl[0].lower())
with open(out_path, 'w') as f:
    f.write('# Lenovo Tab P11 LTE (TB-J606L), from the stock package TB-J606L_S320435_250303_ROW\n')
    f.write('# (Android 11). The J606F tree\'s list without its kernel modules, plus the radio\n')
    f.write('# sections of the Fxtec Pro1-X tree; every entry checked against S320435.\n')
    for h, kept in result:
        if not kept:
            report.append(f'section "{h}" left empty, omitted')
            continue
        f.write(f'\n# {h}\n')
        for e in kept:
            f.write(e + '\n')

# Radio files of the dump that no entry names, for a reading by hand.
pat = re.compile(r'(ril|radio|ims|cne|dpm|qcrild|qti-telephony|telephony|uim|qmi|netmgr|'
                 r'datamodule|data[-_]|rmnet|imsrtp|imsdatadaemon|ipacm|qdma|wfd)', re.I)
cands = []
for part in ('vendor', 'system_ext', 'product', 'odm'):
    root = os.path.join(dump, part)
    for d, _, files in os.walk(root):
        for n in files:
            rel = os.path.relpath(os.path.join(d, n), dump)
            if rel in seen or not pat.search(rel):
                continue
            if '/firmware' in rel or rel.endswith('.ko'):
                continue
            cands.append(rel)
with open(report_path, 'w') as f:
    for line in report:
        f.write(line + '\n')
    f.write(f'\n# {len(cands)} radio-looking files of the dump that no entry names:\n')
    for c in sorted(cands):
        f.write(c + '\n')
total = sum(len(k) for _, k in result)
print(f'{total} entries in {sum(1 for _, k in result if k)} sections; report: {report_path}')
