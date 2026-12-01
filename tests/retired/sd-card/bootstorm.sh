# usage: bootstorm.sh PASSES  - closer to what a boot does than stormtest.sh: 8 readers on
# the image files, 4 more on the files inside the mounted APEX modules (loop devices with
# direct I/O), and a writer that appends to a file on /data and syncs it every 2 seconds.
# Every file is dropped from the page cache first, so each pass reads it from the card.
cd /data/local/tmp
rm -f ipart.* apart.* bs.out.* bs.w.bin
ni=$(wc -l < image-files.sha256); na=$(wc -l < apex-files.sha256)
split -l $(( (ni + 7) / 8 )) image-files.sha256 ipart.
split -l $(( (na + 3) / 4 )) apex-files.sha256 apart.
( while :; do head -c 262144 /dev/urandom >> bs.w.bin; fsync bs.w.bin; sleep 2; done ) &
writer=$!
pass=1
while [ $pass -le $1 ]; do
    /data/local/tmp/evict $(cut -c67- image-files.sha256)
    /data/local/tmp/evict $(cut -c67- apex-files.sha256)
    t0=$(date +%s)
    pids=
    for p in ipart.* apart.*; do ( cd /; sha256sum -c /data/local/tmp/$p 2>&1 | grep -v ': OK$' > /data/local/tmp/bs.out.$p ) & pids="$pids $!"; done
    wait $pids
    bad=$(cat bs.out.* | sed 's/: FAILED.*//' | tr '\n' ' ')
    echo "pass $pass, $(cat /sys/block/sda/queue/max_sectors_kb) KiB, $(sed 's/.*\[\(.*\)\].*/\1/' /sys/block/sda/queue/scheduler): $(( $(date +%s) - t0 )) s, wrong: ${bad:-none}"
    [ -n "$bad" ] && /data/local/tmp/evict $bad
    rm -f bs.out.*
    pass=$((pass + 1))
done
kill $writer 2>/dev/null
rm -f ipart.* apart.* bs.w.bin
echo finished
