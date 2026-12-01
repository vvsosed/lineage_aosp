#!/system/bin/sh
# Brings the notebook's Wi-Fi (rtw88_8821ce) back after its firmware stopped taking
# commands ("failed to send h2c command"): Wi-Fi off and on, with the driver's deep
# power saving off. Restarts the notebook if Wi-Fi has no address two minutes later.
mkdir /data/local/tmp/wifi-recover.lock 2>/dev/null || exit 0
echo "wifi-recover: start" > /dev/kmsg
echo Y > /sys/module/rtw88_core/parameters/disable_lps_deep
svc wifi disable
sleep 6
svc wifi enable
i=0
while [ $i -lt 60 ]; do
    ip -4 addr show wlan0 2>/dev/null | grep -q "inet " && break
    sleep 2
    i=$((i + 1))
done
if ip -4 addr show wlan0 2>/dev/null | grep -q "inet "; then
    sleep 3
    iw dev wlan0 set power_save off
    echo "wifi-recover: wlan0 has an address after $((i * 2)) s; power_save: $(iw dev wlan0 get power_save 2>&1)" > /dev/kmsg
    rmdir /data/local/tmp/wifi-recover.lock
else
    echo "wifi-recover: no address, restarting" > /dev/kmsg
    rmdir /data/local/tmp/wifi-recover.lock
    reboot
fi
