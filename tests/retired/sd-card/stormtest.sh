# usage: stormtest.sh STREAMS BURNERS  - every image file read fresh from the card by
# STREAMS readers at once, with BURNERS processes keeping the CPU busy.
cd /data/local/tmp
rm -f part.* storm.out.*
n=$(wc -l < image-files.sha256)
split -l $(( (n + $1 - 1) / $1 )) image-files.sha256 part.
b=0; burn=
while [ $b -lt $2 ]; do sha256sum /dev/zero > /dev/null 2>&1 & burn="$burn $!"; b=$((b + 1)); done
/data/local/tmp/evict $(cut -c67- image-files.sha256)
t0=$(date +%s)
pids=
for p in part.*; do ( cd /; sha256sum -c /data/local/tmp/$p 2>&1 | grep -v ': OK$' > /data/local/tmp/storm.out.${p#part.} ) & pids="$pids $!"; done
wait $pids
[ -n "$burn" ] && kill $burn 2>/dev/null
bad=$(cat storm.out.* | sed 's/: FAILED.*//' | tr '\n' ' ')
echo "$1 readers, $2 CPU burners, scheduler $(sed 's/.*\[\(.*\)\].*/\1/' /sys/block/sda/queue/scheduler): $(( $(date +%s) - t0 )) s, wrong: ${bad:-none}"
# drop the damaged copies again so that the running system does not use them
[ -n "$bad" ] && /data/local/tmp/evict $bad
rm -f part.* storm.out.*
