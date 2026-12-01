#!/usr/bin/env python3
"""Write a sha256 manifest of the files inside every APEX module of a build.

    apex-manifest.py PRODUCT_OUT WORKDIR > apex-files.sha256

PRODUCT_OUT  out/target/product/<device>
WORKDIR      an empty directory for the unpacked payloads (about 2 GiB)

Lines are "HASH  /apex/NAME/PATH", the path the file has on the running device, so that
`sha256sum -c` on the device checks the copies that the processes there really use. The
check of the .apex files themselves (image-files.sha256) does not do that: apexd mounts
each module through a loop device with direct I/O, so the mounted file system has a page
cache of its own.
"""
import hashlib
import io
import os
import subprocess
import sys
import zipfile


def module_name(manifest_pb):
    # apex_manifest.pb: field 1 (tag 0x0a) is the module name, a short string.
    if manifest_pb[0] != 0x0A:
        raise ValueError("unexpected apex_manifest.pb")
    n = manifest_pb[1]
    return manifest_pb[2:2 + n].decode()


def main():
    product_out, work = sys.argv[1], sys.argv[2]
    found = []
    for part in ("system", "system_ext", "product", "vendor"):
        d = os.path.join(product_out, part, "apex")
        if os.path.isdir(d):
            found += [os.path.join(d, f) for f in sorted(os.listdir(d))
                      if f.endswith((".apex", ".capex"))]
    for path in found:
        z = zipfile.ZipFile(path)
        if path.endswith(".capex"):
            z = zipfile.ZipFile(io.BytesIO(z.read("original_apex")))
        name = module_name(z.read("apex_manifest.pb"))
        img = os.path.join(work, name + ".img")
        with open(img, "wb") as f:
            f.write(z.read("apex_payload.img"))
        with open(img, "rb") as f:
            f.seek(0x438)
            is_ext4 = f.read(2) == b"\x53\xef"
        if not is_ext4:
            os.remove(img)
            print(f"{os.path.basename(path)} -> /apex/{name}: SKIPPED, payload is not ext4",
                  file=sys.stderr)
            continue
        out = os.path.join(work, name)
        os.makedirs(out)
        subprocess.run(["debugfs", "-R", f"rdump / {out}", img],
                       capture_output=True, check=True)
        os.remove(img)
        count = 0
        for root, _dirs, files in os.walk(out):
            for fn in sorted(files):
                p = os.path.join(root, fn)
                if os.path.islink(p) or not os.path.isfile(p):
                    continue
                h = hashlib.sha256()
                with open(p, "rb") as f:
                    for chunk in iter(lambda: f.read(1 << 20), b""):
                        h.update(chunk)
                rel = os.path.relpath(p, out)
                print(f"{h.hexdigest()}  /apex/{name}/{rel}")
                count += 1
        print(f"{os.path.basename(path)} -> /apex/{name}: {count} files", file=sys.stderr)


if __name__ == "__main__":
    main()
