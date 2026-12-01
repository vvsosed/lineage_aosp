#!/system/bin/sh
# Records the Wi-Fi driver's complaints from the kernel log in a file that survives a dead
# connection. Passive: sends nothing over Wi-Fi. One instance per boot.
#   every 5 minutes: uptime, settings, link, and how many complaints the kernel log holds
#   in between: each complaint that comes after a quiet minute, and every 200th of a flood
D=/data/local/tmp
L=$D/wifi-mon.log
B=$(cat /proc/sys/kernel/random/boot_id)
[ "$(cat $D/wifi-mon.boot 2>/dev/null)" = "$B" ] && exit 0
echo "$B" > $D/wifi-mon.boot
status() {
    echo "uptime $(cut -d. -f1 /proc/uptime) power_save=$(iw dev wlan0 get power_save | cut -d' ' -f3) lps_deep_off=$(cat /sys/module/rtw88_core/parameters/disable_lps_deep) aspm_off=$(cat /sys/module/rtw88_pci/parameters/disable_aspm) $(iw dev wlan0 link | grep -E 'freq|signal' | tr -d '\t' | tr '\n' ' ')| in the kernel log: lps $(dmesg | grep -c 'failed to leave lps state') (last $(dmesg | grep 'failed to leave lps state' | tail -n 1 | cut -c2-13)) h2c $(dmesg | grep -c 'failed to send h2c') (last $(dmesg | grep 'failed to send h2c' | tail -n 1 | cut -c2-13)) deep $(dmesg | grep -c 'Deep Power mode')"
}
echo "== start $(date -u +%FT%TZ) $(status)" >> $L
( while true; do sleep 300; echo "hb $(date -u +%T) $(status)" >> $L; done ) &
n=0; prev=0
dmesg -w | grep --line-buffered -E 'rtw88_8821ce|wifi-recover|wlan0: (disconnect|deauth|authenticated|associated)' | while read -r line; do
    case "$line" in
        *"failed to leave lps state"*|*"failed to send h2c"*|*"Deep Power mode"*)
            t=${line#\[}; t=${t%%.*}; t=${t## }; t=${t## }; t=${t## }; t=${t## }; t=${t## }
            n=$((n+1))
            if [ $((t - prev)) -gt 60 ] || [ $((n % 200)) -eq 0 ]; then echo "$n $line" >> $L; fi
            prev=$t;;
        *) echo "- $line" >> $L;;
    esac
done
