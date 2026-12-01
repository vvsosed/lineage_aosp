# usage: poketest.sh LABEL [usbpoke MODE INTERVAL_MS]
# One reader (a single stream, which this card reader has never got wrong) reads the
# test files fresh from the card; with a MODE, usbpoke sends control requests to the card
# reader meanwhile. The test files are the .apex files in /system/apex: nothing uses their
# cached copy (apexd mounts them through loop devices with direct I/O), so a wrong read
# there cannot disturb the running system.
cd /data/local/tmp
dev=/dev/bus/usb/001/$(printf %03d $(cat /sys/bus/usb/devices/1-2/devnum))
grep ' /system/apex/.*\.apex$' check-image-files.sha256 > poke.list
./evict $(cut -c67- poke.list)
e0=$(dmesg | grep -c -E 'reset high-speed USB|I/O error, dev sda|hostbyte=')
poker=
if [ -n "$2" ]; then ./usbpoke $dev $2 1000000 $3 > poke.out 2>&1 & poker=$!; fi
t0=$(date +%s)
bad=$(cd /; sha256sum -c /data/local/tmp/poke.list 2>&1 | grep -v ': OK$' | sed 's/: FAILED.*//' | tr '\n' ' ')
t1=$(date +%s)
[ -n "$poker" ] && kill $poker 2>/dev/null
e1=$(dmesg | grep -c -E 'reset high-speed USB|I/O error, dev sda|hostbyte=')
n=$(wc -l < poke.list); nbad=$(echo $bad | wc -w)
echo "$1: $n files, $((t1 - t0)) s, wrong: $nbad, new reader error lines in the kernel log: $((e1 - e0))"
[ -n "$bad" ] && echo "    $bad" | cut -c1-300
# drop the copies again, wrong ones included
./evict $(cut -c67- poke.list)
