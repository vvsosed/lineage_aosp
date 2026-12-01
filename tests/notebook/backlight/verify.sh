#!/bin/bash
# After the backlight fix: is the composer in charge of the panel's brightness, and does a
# brightness that Android sets arrive at the panel?
#   verify.sh [ADDRESS]          (192.168.1.84; "localhost" for a VM, which has no backlight)
# It sets three levels through Android's display service, reads what the backlight device
# reports, and puts the level back that Android had before.
S="${1:-192.168.1.84}:5555"
adb -s "$S" shell 'su 0 sh -c "
echo == build; getprop ro.build.date; getprop ro.boot.slot_suffix
echo == ueventd rule file; dmesg | grep -E \"ueventd: (Parsing file /vendor/etc/ueventd.virtio.rc|.*ueventd.virtio.rc.*(error|invalid))\" | cut -c1-140; ls -l /vendor/etc/ueventd.virtio.rc 2>&1 | cut -c1-120
echo == backlight files; ls -l /sys/class/backlight/*/brightness /sys/class/backlight/*/bl_power 2>&1 | cut -c1-140
echo == refusals at the backlight directory in the kernel log; dmesg | grep -c \"avc:  denied.*backlight\"
echo == composer; logcat -d -s drmhwc | grep -i -E \"backlight\" | grep -v adbd | head -n 6 | cut -c1-170
echo == display service; dumpsys display | grep -E \"mBacklightAdapter=\" | cut -c1-140
"'
B=/sys/class/backlight/intel_backlight
if adb -s "$S" shell "su 0 test -e $B/brightness"; then
    before=$(adb -s "$S" shell 'dumpsys display' | grep -m1 -E '^ *mScreenBrightness=' | cut -d= -f2 | tr -d '\r ')
    echo "== function (Android's level before: $before, panel at $(adb -s "$S" shell "su 0 cat $B/actual_brightness" | tr -d '\r') of $(adb -s "$S" shell "su 0 cat $B/max_brightness" | tr -d '\r'))"
    for v in 0.2 1.0 0.0354; do      # 0.0354 is the slider's lowest position (setting 10 of 255)
        adb -s "$S" shell "su 0 cmd display set-brightness $v"
        python3 -I -c 'import time; time.sleep(2)'
        echo "   Android level $v -> panel $(adb -s "$S" shell "su 0 cat $B/actual_brightness" | tr -d '\r'), bl_power $(adb -s "$S" shell "su 0 cat $B/bl_power" | tr -d '\r')"
    done
    adb -s "$S" shell "su 0 cmd display set-brightness $before"
    python3 -I -c 'import time; time.sleep(2)'
    echo "   back to $before -> panel $(adb -s "$S" shell "su 0 cat $B/actual_brightness" | tr -d '\r')"
else
    echo "== no intel_backlight device here (a VM): the function cannot be tried"
fi
