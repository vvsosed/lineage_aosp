# usage: writestorm.sh MIB  - write 4 files of MIB each to /data while 8 readers read all
# image files, then read the written files back from the card (single stream) twice.
cd /data/local/tmp
rm -f w.bin w[1-4].bin
i=1; while [ $i -le 4 ]; do dd if=/dev/urandom of=w$i.bin bs=1048576 count=$1 2>/dev/null; i=$((i + 1)); done
for i in 1 2 3 4; do eval h$i=$(sha256sum w$i.bin | cut -c1-16); done
t0=$(date +%s)
sync &
syncpid=$!
p=0
while kill -0 $syncpid 2>/dev/null; do sh /data/local/tmp/stormtest.sh 8 0; p=$((p + 1)); done
echo "writes reached the card after $(( $(date +%s) - t0 )) s ($p read passes meanwhile)"
for pass in 1 2; do
    /data/local/tmp/evict w1.bin w2.bin w3.bin w4.bin
    out=
    for i in 1 2 3 4; do
        h=$(sha256sum w$i.bin | cut -c1-16); eval want=\$h$i
        [ $h = $want ] && out="$out ok" || out="$out DIFFERENT"
    done
    echo "written files read back from the card, pass $pass:$out"
done
