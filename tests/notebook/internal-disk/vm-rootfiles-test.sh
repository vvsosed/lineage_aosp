#!/bin/bash
# Tests the storage "Android system" (the root service tm1709-rootfiles and its mount) in
# a test VM. For a VM only: it creates and deletes files below /data/local/tmp.
#
#     vm-rootfiles-test.sh          (the VM is localhost:5555)
#
# Asked as root through the mount, as the Files app's storage provider through the
# provider ("content" of the shell goes through the provider's process), and as other
# users, who must be refused.
set -u
a() { adb -s localhost:5555 "$@" < /dev/null; }
M=/mnt/media_rw/android
P=content://com.android.externalstorage.documents
fail=0
ok() { echo "ok:     $*"; }
bad() { echo "FAILED: $*"; fail=1; }

state=$(a shell getprop init.svc.tm1709-rootfiles | tr -d '\r')
mount=$(a shell "grep ' $M ' /proc/mounts" | tr -d '\r')
[[ "$state" == running && "$mount" == *fuse* ]] && ok "service running, mounted: ${mount:0:110}" || bad "service '$state', mount '$mount'"

top=$(a shell "su 0 ls -1 $M" | tr -d '\r' | tr '\n' ' ')
echo "        top level: $top"
for want in data system vendor product apex metadata mnt; do
    [[ " $top " == *" $want "* ]] || bad "top level lacks $want"
done
for not in proc sys dev bin etc sdcard d storage data_mirror; do
    [[ " $top " == *" $not "* ]] && bad "top level shows $not"
done
[[ $fail == 0 ]] && ok "top level: the directories are there; no proc, sys, dev, no symbolic links, no storage and no data_mirror"
# the second views of the storages (shared storage, the disks vold mounts, this mount)
inside=$(a shell "su 0 ls -1 $M/mnt" | tr -d '\r' | tr '\n' ' ')
second=0
for not in media_rw user pass_through runtime androidwritable installer; do
    [[ " $inside " == *" $not "* ]] && { bad "mnt shows $not"; second=1; }
done
[[ " $inside " == *" vendor "* ]] || { bad "mnt lacks vendor ($inside)"; second=1; }
[[ $second == 0 ]] && ok "mnt shows no second view of a storage (there: $inside)"
out=$(a shell "su 0 ls $M/mnt/media_rw 2>&1; su 0 ls $M/storage/emulated 2>&1" | tr -d '\r' | tr '\n' ' ')
[[ "$(grep -o 'No such file' <<< "$out" | wc -l)" == 2 ]] && ok "mnt/media_rw and storage cannot be reached by name either" || bad "second views by name: $out"

# a file no app can read, as root and through the provider
real=$(a shell 'su 0 sha256sum /data/system/packages.list' | cut -c1-64)
viaroot=$(a shell "su 0 sha256sum $M/data/system/packages.list" | cut -c1-64)
viaprov=$(a shell "content read --user 10 --uri $P/document/android-system%3Adata%2Fsystem%2Fpackages.list" | sha256sum | cut -c1-64)
[[ -n "$real" && "$real" == "$viaroot" ]] && ok "read as root: /data/system/packages.list, same checksum" || bad "read as root: $real / $viaroot"
[[ "$real" == "$viaprov" ]] && ok "read through the storage provider: same checksum" || bad "read through the provider: $real / $viaprov"
roots=$(a shell "content query --user 10 --uri $P/root --projection root_id:title:flags" | tr -d '\r' | grep android-system)
[[ -n "$roots" ]] && ok "the provider offers: $roots" || bad "the provider does not offer the storage"
kids=$(a shell "content query --user 10 --uri $P/document/android-system%3Adata%2Flocal/children --projection document_id:flags" | tr -d '\r' | grep -c 'document_id=')
[[ "$kids" -ge 1 ]] && ok "the provider lists data/local: $kids entries" || bad "the provider lists nothing in data/local"

# sizes and dates in a listing (the first version of the service gave the kernel the type
# of each entry only, and the provider then listed every file with 0 bytes and no date)
real=$(a shell 'su 0 stat -c %s /system/etc/security/otacerts.zip' | tr -d '\r')
row=$(a shell "content query --user 10 --uri $P/document/android-system%3Asystem%2Fetc%2Fsecurity/children --projection document_id:_size:last_modified" | tr -d '\r' | grep otacerts.zip)
[[ "$row" == *"_size=$real,"* && "$row" != *"last_modified=NULL"* ]] && ok "a listing has the files' sizes and dates (${row#*document_id=})" || bad "listing: $row (real size $real)"

# other users: refused, also with the group that may enter /mnt/media_rw
for who in 2000,1077 10999,1077 1000,1077; do
    out=$(a shell "su $who ls $M/data 2>&1 | head -1" | tr -d '\r')
    [[ "$out" == *"ermission denied"* ]] && ok "user $who is refused: $out" || bad "user $who: $out"
done
echo "        $(a shell 'su 0 dmesg' | grep 'tm1709-rootfiles: refused' | tail -1 | sed -E 's/^.*tm1709-rootfiles:/tm1709-rootfiles:/')"

# writing as root through the mount: owner and label of the directory
a shell "su 0 sh -c 'echo hello > $M/data/local/tmp/rootfiles-new.txt; mkdir $M/data/local/tmp/rootfiles-dir'"
line=$(a shell 'su 0 ls -lZd /data/local/tmp/rootfiles-new.txt /data/local/tmp/rootfiles-dir /data/local/tmp' | tr -d '\r' | awk '{print $1, $3, $4, $5, $NF}')
echo "$line" | sed 's/^/        /'
n=$(echo "$line" | grep -c 'shell shell u:object_r:shell_data_file:s0')
[[ "$n" == 3 ]] && ok "a new file and a new directory have the owner and the label of the directory they are in" || bad "owner or label of the new entries"
[[ "$(a shell 'cat /data/local/tmp/rootfiles-new.txt' | tr -d '\r')" == hello ]] && ok "the shell user reads the new file" || bad "the shell user cannot read the new file"
# the provider writes into an existing file
echo "written through the provider $(date -u +%T)" > /tmp/rootfiles-w.$$
adb -s localhost:5555 shell "content write --user 10 --uri $P/document/android-system%3Adata%2Flocal%2Ftmp%2Frootfiles-new.txt" < /tmp/rootfiles-w.$$
[[ "$(a shell 'su 0 cat /data/local/tmp/rootfiles-new.txt' | tr -d '\r')" == "$(cat /tmp/rootfiles-w.$$)" ]] && ok "the provider wrote the file" || bad "write through the provider"
rm -f /tmp/rootfiles-w.$$
a shell "su 0 sh -c 'mv $M/data/local/tmp/rootfiles-new.txt $M/data/local/tmp/rootfiles-dir/moved.txt && rm $M/data/local/tmp/rootfiles-dir/moved.txt && rmdir $M/data/local/tmp/rootfiles-dir'"
left=$(a shell 'su 0 ls /data/local/tmp' | tr -d '\r' | grep -c rootfiles)
[[ "$left" == 0 ]] && ok "rename, delete and rmdir through the mount" || bad "left behind: $left entries"

# places that must not change
for where in metadata mnt/vendor/persist system vendor; do
    out=$(a shell "su 0 sh -c 'echo x > $M/$where/rootfiles-test; ls $M/$where/rootfiles-test' 2>&1" | tr -d '\r' | tr '\n' ' ')
    [[ "$out" == *"Read-only file system"* && "$out" == *"No such file"* ]] && ok "/$where cannot be written: ${out:0:90}" || bad "/$where: $out"
done
canw=$(a shell "content query --user 10 --uri $P/document/android-system%3Ametadata --projection flags; content query --user 10 --uri $P/document/android-system%3Adata%2Flocal%2Ftmp --projection flags" | tr -d '\r' | tr '\n' ' ')
echo "        document flags of metadata and of data/local/tmp (8 = a folder that takes new files): $canw"

# directories that stay: the top level and mount points. Not to be removed or renamed, and
# Files is told so (flags: 4 delete, 8 new files, 64 rename, 256 move)
a shell "su 0 mkdir -p /data/local/tmp/rootfiles-keep"
for where in data tmp mnt/vendor/bootlog; do
    out=$(a shell "su 0 sh -c 'rmdir $M/$where; mv $M/$where $M/$where-renamed' 2>&1" | tr -d '\r' | tr '\n' ' ')
    [[ "$(grep -o 'busy' <<< "$out" | wc -l)" == 2 ]] && ok "/$where can be neither removed nor renamed: ${out:0:100}" || bad "/$where: $out"
done
flag() { a shell "content query --user 10 --uri $P/document/android-system%3A$1 --projection flags" | tr -d '\r' | sed -n 's/.*flags=\([0-9]*\).*/\1/p'; }
top=$(flag data); below=$(flag data%2Flocal)
[[ -n "$top" && -n "$below" ]] || bad "no document flags (data: '$top', data/local: '$below')"
[[ -n "$top" && $(( top & 332 )) == 0 ]] && ok "Files is offered no delete, rename or new folder for the top directory data (flags $top)" || bad "flags of data: $top"
[[ -n "$below" && $(( below & 332 )) == 332 ]] && ok "one level down everything is offered (data/local: flags $below)" || bad "flags of data/local: $below"
kept=$(a shell 'su 0 ls -d /data/local/tmp/rootfiles-keep /data/local /tmp /mnt/vendor/bootlog 2>&1' | tr -d '\r' | grep -c '^/')
a shell "su 0 rmdir /data/local/tmp/rootfiles-keep"
[[ "$kept" == 4 ]] && ok "everything is still there" || bad "something is gone ($kept of 4)"

a shell 'su 0 dmesg' | grep -E 'avc: +denied' | grep -E 'rootfiles|fuse|externalstorage' | sed -E 's/^.*avc: +denied/        denied/' | cut -c1-200 | awk '!seen[$0]++' | head -6
(( fail )) && { echo "RESULT: failed"; exit 1; }
echo "RESULT: the storage \"Android system\" works as meant"
