#!/usr/bin/env python3
"""Reset repositories that `repo sync` initialised but never finished downloading.

Why: `repo` (seen with v2.73) keeps `--depth=1` only for projects that are new or already
shallow. A project whose directories were created but whose first download was interrupted
counts as "existing and not shallow", so the next sync fetches its FULL history instead of
the latest version only. Removing the empty project directories makes it new again.

A project is reset only if its object store holds no finished pack and no loose objects,
so no completed download is ever removed. Leftover `tmp_pack_*` files of interrupted
downloads are removed everywhere; git never resumes them.

    scripts/reset-unfetched.py --list FILE [--src TREE]          dry run: only report
    scripts/reset-unfetched.py --list FILE [--src TREE] --apply  remove

FILE is the output of `repo list` ("path : name" per line). TREE is $AOSP_SRC (scripts/env.sh)
unless given. Refuses to apply while a download is active (a process is working inside .repo).
"""
import argparse
import glob
import os
import shutil
import sys

sys.dont_write_bytecode = True      # no __pycache__ in scripts/
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))     # for python3 -I too
from env_settings import setting  # noqa: E402

def has_objects(objdir):
    objects = os.path.join(objdir, "objects")
    if glob.glob(os.path.join(objects, "pack", "*.pack")):
        return True
    for entry in glob.glob(os.path.join(objects, "[0-9a-f][0-9a-f]")):
        if os.listdir(entry):
            return True
    return False


def active_downloads(repo_dir):
    """PIDs of processes working inside .repo (git fetch, index-pack and the like)."""
    real = os.path.realpath(repo_dir)
    pids = []
    for pid in filter(str.isdigit, os.listdir("/proc")):
        if int(pid) == os.getpid():
            continue
        try:
            cwd = os.readlink(f"/proc/{pid}/cwd")
        except OSError:
            continue
        if cwd == real or cwd.startswith(real + os.sep):
            pids.append(pid)
    return pids


def tree_bytes(path):
    total = 0
    for root, _dirs, files in os.walk(path):
        for name in files:
            try:
                total += os.lstat(os.path.join(root, name)).st_size
            except OSError:
                pass
    return total


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--src", help="source tree (the directory that contains .repo); default: $AOSP_SRC")
    ap.add_argument("--list", required=True, help="output of `repo list`")
    ap.add_argument("--apply", action="store_true", help="remove; without it only report")
    args = ap.parse_args()
    args.src = args.src or setting("AOSP_SRC")

    repo_dir = os.path.join(args.src, ".repo")
    if not os.path.isdir(repo_dir):
        sys.exit(f"ERROR: no .repo in {args.src}")

    projects = []
    with open(args.list) as f:
        for line in f:
            if " : " in line:
                path, name = line.rstrip("\n").split(" : ", 1)
                projects.append((path, name))
    if not projects:
        sys.exit(f"ERROR: no projects in {args.list}")

    fetched = {}
    for _path, name in projects:
        if name not in fetched:
            fetched[name] = has_objects(os.path.join(repo_dir, "project-objects", name + ".git"))

    reset = []  # (path, name, gitdir, objdir)
    for path, name in projects:
        gitdir = os.path.join(repo_dir, "projects", path + ".git")
        objdir = os.path.join(repo_dir, "project-objects", name + ".git")
        if not fetched[name] and (os.path.isdir(gitdir) or os.path.isdir(objdir)):
            reset.append((path, name, gitdir, objdir))

    tmp_packs = glob.glob(os.path.join(repo_dir, "project-objects", "**", "objects", "pack", "tmp_pack_*"), recursive=True)
    active = active_downloads(repo_dir)

    reset_bytes = sum(tree_bytes(d) for d in {r[3] for r in reset})
    reset_objdirs = {r[3] for r in reset}
    stray = [t for t in tmp_packs if not any(t.startswith(d + os.sep) for d in reset_objdirs)]
    stray_bytes = sum(os.path.getsize(t) for t in stray)

    print(f"projects listed:                     {len(projects)}")
    print(f"repositories with a finished download: {sum(fetched.values())} of {len(fetched)}")
    print(f"projects to reset (never finished):  {len(reset)}  ({reset_bytes / 2**30:.1f} GiB of partial data)")
    print(f"stray temporary packs elsewhere:     {len(stray)}  ({stray_bytes / 2**30:.1f} GiB)")
    for path, name, _g, _o in reset[:8]:
        print(f"    {path}  ({name})")
    if len(reset) > 8:
        print(f"    ... and {len(reset) - 8} more")

    if not args.apply:
        print("Dry run: nothing was removed.")
        return
    if active:
        sys.exit(f"ERROR: {len(active)} process(es) are working inside .repo; stop the sync before applying")

    for path, _name, gitdir, objdir in reset:
        for d in (gitdir, objdir):
            if os.path.isdir(d):
                shutil.rmtree(d)
        dotgit = os.path.join(args.src, path, ".git")
        if os.path.islink(dotgit) and not os.path.exists(dotgit):
            os.unlink(dotgit)
    for t in stray:
        try:
            os.unlink(t)
        except FileNotFoundError:
            pass
    print(f"Removed: {len(reset)} project(s) reset, {len(stray)} stray temporary pack(s) deleted.")


if __name__ == "__main__":
    main()
