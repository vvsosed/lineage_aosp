#!/system/bin/sh
# One change only: the driver's deep power-save mode off. The parameter is read when the
# chip is switched on, so Wi-Fi goes off and on. Power save itself stays as Android set it.
mkdir /data/local/tmp/wifi-deep-off.lock 2>/dev/null || exit 0
echo "wifi-recover: deep LPS off, Wi-Fi off and on" > /dev/kmsg
echo Y > /sys/module/rtw88_core/parameters/disable_lps_deep
svc wifi disable; sleep 6; svc wifi enable
n=0
while [ $n -lt 60 ]; do
    ip -4 addr show wlan0 2>/dev/null | grep -q "inet " && break
    sleep 2; n=$((n+1))
done
echo "wifi-recover: address after $((n*2)) s, $(iw dev wlan0 get power_save), disable_lps_deep=$(cat /sys/module/rtw88_core/parameters/disable_lps_deep)" > /dev/kmsg
echo "== deep-off $(date -u +%FT%TZ) uptime $(cut -d. -f1 /proc/uptime) $(iw dev wlan0 get power_save) lps_deep_off=$(cat /sys/module/rtw88_core/parameters/disable_lps_deep)" >> /data/local/tmp/wifi-mon.log
rmdir /data/local/tmp/wifi-deep-off.lock
