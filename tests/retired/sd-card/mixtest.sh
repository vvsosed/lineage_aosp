# usage: mixtest.sh MIB   - write MIB of random data to /data while the read test runs,
# then read the written file back from the card twice.
cd /data/local/tmp
rm -f w.bin
dd if=/dev/urandom of=w.bin bs=1048576 count=$1 2>/dev/null
h0=$(sha256sum w.bin | cut -c1-16)
echo "written file, as written (from memory): $h0"
t0=$(date +%s)
sync &
syncpid=$!
p=1
while kill -0 $syncpid 2>/dev/null; do
    sh /data/local/tmp/readtest.sh 1 | sed "s/^pass 1/read pass $p during the write/"
    p=$((p + 1))
done
echo "write reached the card after $(( $(date +%s) - t0 )) s"
for i in 1 2; do
    /data/local/tmp/evict w.bin
    t0=$(date +%s)
    h=$(sha256sum w.bin | cut -c1-16)
    echo "written file, read back from the card ($(( $(date +%s) - t0 )) s): $h $([ $h = $h0 ] && echo same || echo DIFFERENT)"
done
