# usage: readtest.sh PASSES   - fresh reads of the test set, one line per pass
cd /
files=$(cut -c67- /data/local/tmp/testset.sha256)
p=1
while [ $p -le $1 ]; do
    /data/local/tmp/evict $files
    t0=$(date +%s)
    bad=$(sha256sum -c /data/local/tmp/testset.sha256 2>&1 | grep -v ': OK$' | tr '\n' ' ')
    echo "pass $p: $(( $(date +%s) - t0 )) s, wrong: ${bad:-none}"
    p=$((p + 1))
done
