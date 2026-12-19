---
name: cleanup
description: Use when a disk of this project runs short of space or a build stops for lack of it, when the user asks to clean up, free space or remove old build output, VM disks, caches or logs, or says that a project folder (~/aosp, AOSP_WORK, AOSP_ROOT, the source tree, the build output) is too big.
---

# Cleaning up the project's disk space

Measure before judging, and remove only what the user's words cover. A size in a file manager
is not what a removal gives back: only the free space before and after is.

## Steps

1. **Which folder.** `AOSP_WORK` (default `~/aosp`: build output, VM disks, ccache, logs; the
   fast disk) is not `AOSP_ROOT` (the source tree, 141 GiB on 2026-12-19). If the user said
   `AOSP_ROOT`, "the folder" or "the project", name both with their paths and ask which is
   meant; measuring meanwhile costs nothing. In the source tree nothing can go (no history,
   no leftovers); what it could gain is compression, 43 %, the user's decision
   (`docs/notes/build.md`). After a build that stopped, the end of
   `~/aosp/logs/aosp-build.log` names the path that ran full; a stopped build resumes where
   it was.
2. **Measure.** `scripts/disk-usage.py` (reads only) and
   `command df -B1M --output=avail "$(scripts/env_settings.py AOSP_WORK)"`.
3. **Who chose what goes?**
   - The user named it and told you to go: remove that and nothing next to it. Say the number
     of paths and the cost in the message that starts the removal.
   - Otherwise say what is large and what is free, and remove nothing yet. Ask how much
     they need if they did not say. If that is more than is free, propose from the table,
     top row first (skip a row that returns nothing now), each item with what it returns and
     costs, and end with the question that names the items.

   A notebook build rewrites 27.5 GiB by `du` in its product folder (2026-12-18); the least
   free space it needs was never measured. Say so when a plan leaves less than that free.
   The report counts in GiB: a user's 40 GB are 37.3 GiB.
4. **Remove** with no VM and no build container running (`pgrep qemu`, `docker ps`). Files:
   one `rm -rf -- PATH …` per item (a row of the table), every path written out (a product
   is about 40 paths).
   The harness's safety check refused a removal inside `bash -c` and one with a variable in
   the path: do not work around it. A list of hundreds of paths (`--variants`) is the user's
   to run; give them the line to type:
   `! scripts/disk-usage.py --variants arm --print0 | xargs -0 rm -rf --`
5. **Prove** after each item: `sync`, some seconds, `df` again (it moves by 0.3 GiB by
   itself). Report what came back, not what was estimated.
6. **Record** under "The working folder's size" in `docs/notes/build.md`: what went, free
   space before and after. If a product with images went (not the kernel stage): the
   `~/aosp/out` row of `CLAUDE.md`, the state tables of `README.md` and of that machine's
   guide in `docs/`.

## What can go, cheapest first

A VM's disk file returns the report's "gives back at most", ccache about its size, build
output about half of its `du` size and its analysis files a tenth (estimates of 2026-12-19).

| Item | Cost | How |
|---|---|---|
| Older stand-in disks: `vm-pw/disk-at-*` with their `OVMF_VARS.card.at-*`, all but the pair of the notebook's current build | None | Which pair stays and how it is made: `docs/notes/notebook-power-button.md` |
| The file indexer's index, when it is several GiB | Desktop search is incomplete until it has indexed again | If the report says that it indexes the working folder, first `balooctl6 config add excludeFolders DIR`. Then `balooctl6 purge` |
| ccache entries not used for 30 days | A later full build compiles them again | `scripts/container.sh ccache --evict-older-than 30d` (the image's ccache 4.9.1 has it) |
| Kernel stage: the analysis files of `lineage_tm1709` and its folder `target/product/tm1709` (the kernel's objects) | The next kernel stage starts from scratch, about 13 minutes. The prebuilt kernel in the source tree stays, so notebook builds go on | `scripts/disk-usage.py --paths lineage_tm1709 --shared-folder`, after a look at the folder (next paragraph) |
| One product's output | Its next build is a full one: about an hour while another product of its architecture stays. Its images go with it: nothing to flash, `check.sh --images` skips its tests, and they may be the only copy of what the device runs (`CLAUDE.md`'s first table: what each machine runs) | `scripts/disk-usage.py --paths PRODUCT` |
| All of ccache | Every later full build compiles all C and C++ anew | `scripts/container.sh ccache -C` |
| Every product of an architecture | A full build: the tablet's first took 5.5 hours | Each product as above, then `--variants arm` or `x86` |

- **`--paths`** goes by the exact product name and prints one path per line, the product
  folder among them. A product folder that another product uses too is left out and named
  on the standard error output: look at it (`ls -la`). With only leftover text files of the
  other product there, the folder is this product's and `--shared-folder` lists it; with
  more of the other product (images, a build's work), it needs the user's word as well.
- **`--variants`** only when no product of that architecture keeps images in its product
  folder (the tablet's products are arm, the notebook's and the VM's x86). Say the list's
  count (`| wc -l`). Never `common` or `host`: every product's.
- Small leftovers that neither list names (`out/soong/dexpreopt_arm64`, 0.2 GiB) may stay.

## What stays unless the user names it

Everything that the table does not name. What a user most often expects to go:

- The output and intermediates of the product that is built next (ask which, if the
  conversation does not say).
- `vm-pw/disk.img`, its stand-in pair, the stick and hard disk stand-ins; `vm/` (cannot be
  made again without a full build).
- `tab/` (Lenovo's firmware and the tablet's way back), `apps/` (pinned downloads), `logs/`
  (the notes point into it).
- Docker images of other projects, snapshots, anything that needs `sudo`, `btrfs balance` or
  `defragment`: the user's own decisions.

## Sizes mislead

| What you see | What is true |
|---|---|
| `du`, a file manager | Counted before compression |
| Two VM disk files of 12 GiB each | A copy shares its space with the original: each gives back nothing alone |
| A VM disk file that should compress | btrfs stops compressing a file after a piece that did not shrink: it is stored in full |
| `*.zip_XXXXXX` in a product folder | More names of one file: removing them returns nothing |
| An estimate | On 2026-12-19 an estimate of 38 GiB returned 58.4 |
| `lineage_J606L*`, `tm1709*` | Patterns that also take the `_car` product: use `--paths` |
| A product's name | Not its folder: `aosp_vm_x86_64` builds into `virtio_x86_64` |
| The source disk shows half its size | It stores data twice (profile DUP) |
