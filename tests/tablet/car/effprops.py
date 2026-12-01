#!/usr/bin/env python3
# effprops.py TABLET_OUT CAR_OUT: the properties of the tablet's build whose effective value
# (init's load order: a later partition overrides an earlier one) is missing or different in
# the car's build, one line each; the build's own names and dates are left out.
import os, re, sys
ORDER = ["system/etc/prop.default", "system/build.prop", "system_ext/etc/build.prop",
         "system/system_dlkm/etc/build.prop", "vendor/default.prop", "vendor/build.prop",
         "vendor/vendor_dlkm/etc/build.prop", "vendor/odm_dlkm/etc/build.prop",
         "vendor/odm/etc/build.prop", "product/etc/build.prop"]
VOLATILE = re.compile(r'^(ro\.([a-z_]+\.)?build\.(date|date\.utc|fingerprint|id|version\.incremental|'
                      r'description|display\.id|tags|type|uuid|flavor|product)|ro\.product\.([a-z_]+\.)?name|'
                      r'ro\.bootimage\.|ro\.lineage\.(version|display\.version)|ro\.modversion)')
def effective(out):
    d = {}
    for f in ORDER:
        p = os.path.join(out, f)
        if not os.path.exists(p):
            continue
        for line in open(p, errors="replace"):
            line = line.strip()
            if line and not line.startswith(("#", "import ")) and "=" in line:
                k, v = line.split("=", 1)
                d[k.strip()] = v.strip()
    return d
tab, car = effective(sys.argv[1]), effective(sys.argv[2])
if not tab or not car:
    sys.exit("no properties read")
for k in sorted(tab):
    if not VOLATILE.match(k) and car.get(k) != tab[k]:
        print(f"{k}: tablet '{tab[k]}', car '{car.get(k, '-')}'")
