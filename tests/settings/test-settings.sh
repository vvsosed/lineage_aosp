#!/usr/bin/env bash
# The folders and settings of a PC: local.env, scripts/env.sh, scripts/env_settings.py and what
# container.sh does with them, in a copy of scripts/ with a home of its own; docker is a stand-in.
# Also: no script or test names a folder of one PC. Host side, no device, no source tree:
#   tests/settings/test-settings.sh   (exit code = failures)
set -u
repo="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
fails=0
fail() { echo "FAIL $*"; fails=$((fails + 1)); }
p="$w/a project"; mkdir -p "$p" "$w/home" "$w/bin"     # a space in the path, on purpose
cd "$w" || exit 1
cp -r "$repo/scripts" "$p/"
cat > "$w/bin/docker" <<'DOCKER'
#!/bin/sh
printf '%s\n' "$@" >> "$DOCKER_LOG"
DOCKER
chmod +x "$w/bin/docker"
clean() { env -i PATH="$w/bin:$PATH" HOME="$w/home" DOCKER_LOG="$w/docker.log" "$@"; }
# value [NAME=value ...] VARIABLE: what a script that sources env.sh gets
value() { clean "${@:1:$#-1}" bash -euo pipefail -c 'source "$1/scripts/env.sh"; printf %s "${!2}"' _ "$p" "${!#}" 2>&1; }
want() { local label="$1" expected="$2"; shift 2; local got; got="$(value "$@")"
         [[ "$got" == "$expected" ]] || fail "$label: ${!#} is '$got', want '$expected'"; }
local_env() { printf '%s\n' "$@" > "$p/local.env"; }

# 1. A fresh clone: nothing is set.
# The steps after this one write into the source tree that env.sh names, so it must name none:
# with a default in env.sh the first run of this test took the patches out of the real tree
# (2026-12-17).
for v in AOSP_ROOT AOSP_SRC; do
    got="$(value "$v")"
    [[ -z "$got" ]] || { echo "FAIL fresh clone: $v is '$got', want nothing. Stopped: the next steps would write there."; exit 1; }
done
want "fresh clone" "$w/home/aosp" AOSP_WORK
out="$(clean "$p/scripts/container.sh" true 2>&1)" && fail "fresh clone: container.sh exits with 0"
grep -q 'AOSP_ROOT is not set' <<<"$out" && grep -q 'local.env' <<<"$out" || fail "fresh clone: container.sh does not say what to do: $out"
[[ ! -e "$w/docker.log" ]] || fail "fresh clone: docker was started"
for f in install_project_device install_project_apps apply_project_patches revert_project_patches kernel_source_show kernel_source_hide; do
    out="$(clean bash -c 'source "$1/scripts/env.sh"; "$2"' _ "$p" "$f" 2>&1)" && fail "fresh clone: $f runs without a source tree"
    grep -q 'AOSP_ROOT is not set' <<<"$out" || fail "fresh clone: $f: $out"
done

want "AOSP_SRC alone" "/one"      AOSP_SRC=/one/tree AOSP_ROOT

# 2. local.env, the way people write such files.
local_env "AOSP_ROOT=$w/disk/aosp"
want "plain" "$w/disk/aosp"              AOSP_ROOT
want "plain" "$w/disk/aosp/lineage-24.0" AOSP_SRC
want "the environment wins" "/elsewhere/lineage-24.0" AOSP_ROOT=/elsewhere AOSP_SRC
local_env '# a comment' '' '  export AOSP_ROOT="/a disk/aosp"   # the big one' 'AOSP_WORK=~/work' 'AOSP_OUT=$HOME/out   ' "BUILD_JOBS='6'"
want "quotes and a comment" "/a disk/aosp" AOSP_ROOT
want "~"                    "$w/home/work" AOSP_WORK
want "\$HOME"               "$w/home/out"  AOSP_OUT
want "single quotes"        "6"            BUILD_JOBS
want "derived"              "$w/home/work/vm-car" AOSP_DEVICE=virtio_x86_64_car VM_DIR
printf 'AOSP_ROOT=/dos/aosp\r\nAOSP_WORK=/last/line' > "$p/local.env"
want "Windows line end"     "/dos/aosp"    AOSP_ROOT
want "no newline at the end" "/last/line"  AOSP_WORK
local_env 'AOSP_WORK=/x' 'AOSP_ROOT = /y'
out="$(value AOSP_ROOT)" && fail "a line that is not NAME=value is accepted"
grep -q 'local.env, line 2' <<<"$out" || fail "a line that is not NAME=value: no line number: $out"
local_env 'AOSP_ROOT=disk/aosp'
out="$(clean "$p/scripts/container.sh" true 2>&1)" && fail "a relative AOSP_ROOT is accepted"
grep -q 'absolute' <<<"$out" || fail "a relative AOSP_ROOT: $out"
local_env "AOSP_ROOT=$w/big disk/aosp"
out="$(clean "$p/scripts/container.sh" true 2>&1)" && fail "a folder with a space is accepted (Android's build stops there, after hours of download)"
grep -q 'space' <<<"$out" || fail "a folder with a space: $out"

# 3. The template: it can be read, and copied as it is it asks for the one folder.
cp "$repo/local.env.example" "$p/local.env" 2>/dev/null || fail "no local.env.example"
want "the template as it is" "" AOSP_ROOT
git -C "$repo" check-ignore -q local.env || fail "git does not ignore local.env"
git -C "$repo" check-ignore -q local.env.example && fail "git ignores local.env.example"

# 4. container.sh: the folders of local.env are made, mounted and passed on.
local_env "AOSP_ROOT=$w/disk/aosp" "AOSP_WORK=$w/fast" "BUILD_JOBS=6"
clean "$p/scripts/container.sh" true > "$w/out" 2>&1 || fail "container.sh: $(tail -n 1 "$w/out")"
for a in "$w/disk/aosp:$w/disk/aosp" "$w/fast:$w/fast" "$w/fast/out:$w/disk/aosp/lineage-24.0/out" "AOSP_ROOT=$w/disk/aosp" \
         "AOSP_SRC=$w/disk/aosp/lineage-24.0" "AOSP_WORK=$w/fast" BUILD_JOBS; do
    grep -qxF -- "$a" "$w/docker.log" 2>/dev/null || fail "container.sh does not pass $a"
done
[[ -d "$w/disk/aosp/lineage-24.0/out" && -d "$w/fast/ccache" ]] || fail "container.sh did not make the folders"

# 5. Python, and a shell that is not bash, get the same values.
for v in AOSP_SRC AOSP_WORK AOSP_OUT VM_DIR; do
    got="$(clean "$p/scripts/env_settings.py" $v 2>&1)"
    [[ "$got" == "$(value $v)" ]] || fail "env_settings.py $v: '$got', want '$(value $v)'"
done
for c in "|$w/fast/vm/qmp.sock" "AOSP_DEVICE=virtio_x86_64_car|$w/fast/vm-car/qmp.sock" "VM_DIR=/v|/v/qmp.sock"; do
    for flag in "" -I; do
        got="$(clean ${c%%|*} python3 $flag -c 'import importlib.util as u, sys
s = u.spec_from_file_location("qmp", sys.argv[1]); m = u.module_from_spec(s); s.loader.exec_module(m); print(m.sock_path())' "$p/scripts/qmp.py" 2>&1 | tail -n 1)"
        [[ "$got" == "${c#*|}" ]] || fail "qmp.py (python3 $flag) with '${c%%|*}': socket '$got', want '${c#*|}'"
    done
done
echo "nonsense" > "$p/local.env"
out="$(clean "$p/scripts/env_settings.py" AOSP_SRC 2>&1)" && fail "env_settings.py hides an error in local.env"
grep -q 'local.env, line 1' <<<"$out" || fail "env_settings.py: no reason given: $out"

# 6. No folder of one PC in the code. ~/aosp is the default of AOSP_WORK: env.sh alone may say so.
cd "$repo" || exit 1
hits="$(git grep -n 'Sosed''Data' -- ':!*.md')"
[[ -z "$hits" ]] || fail "$(wc -l <<<"$hits") lines name a disk of one PC: $(head -n 3 <<<"$hits" | cut -d: -f1,2 | tr '\n' ' ')"
hits="$(git grep -nE '(~|\$HOME|\$\{HOME\})"?/aosp' -- 'scripts/*.sh' 'tests/*.sh' ':!scripts/env.sh' ':!tests/settings' \
            | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#'
        git grep -nE 'expanduser\(.~/aosp|"aosp", "logs"' -- '*.py')"
[[ -z "$hits" ]] || fail "$(wc -l <<<"$hits") lines name ~/aosp where a variable belongs: $(head -n 3 <<<"$hits" | cut -d: -f1,2 | tr '\n' ' ')"

# 7. Every script and test that sources env.sh by a path from its own folder finds it there.
while IFS=: read -r f line; do
    rel="$(sed -E 's#^source "\$\(dirname "\$\{BASH_SOURCE\[0\]\}"\)(/[^"]*)".*#\1#' <<<"$line")"
    [[ -f "$(dirname "$f")$rel" ]] || fail "$f: no $(dirname "$f")$rel"
done < <(git grep -E '^source "\$\(dirname "\$\{BASH_SOURCE\[0\]\}"\)/' -- '*.sh')

echo "failures: $fails"
exit "$fails"
