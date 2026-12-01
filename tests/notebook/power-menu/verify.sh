#!/bin/bash
# After the power menu change: what does the running notebook say? Reads only, presses nothing.
#   verify.sh [ADDRESS]      (192.168.1.84; "localhost" for a VM)
S="${1:-192.168.1.84}:5555"
adb -s "$S" shell 'su 0 sh -c "
echo == build; getprop ro.build.date; getprop ro.boot.slot_suffix; cat /proc/uptime; grep -o -E \"BOOT_IMAGE=[^ ]+\" /proc/cmdline
echo == power key policy; dumpsys window policy | grep -E \"mShortPressOnPowerBehavior|mLongPressOnPowerBehavior\"
echo == overlay values
cmd overlay lookup --user 0 android android:integer/config_shortPressOnPowerBehavior
cmd overlay lookup --user 0 android android:bool/config_supportLongPressPowerWhenNonInteractive
cmd overlay lookup --user 0 android android:array/config_globalActionsList
echo == power buttons; grep -A1 -E \"Name=.Power Button\" /proc/bus/input/devices | grep -E \"^P:\"
echo == earlier fixes still there
getprop vendor.hwc.drm.min_display_brightness; settings get --user 10 system screen_off_timeout
dumpsys battery | grep -E \"AC powered|status:|level:\"
echo == wakefulness; dumpsys power | grep -m1 -o -E \"mWakefulness=[A-Za-z]+\"
echo == crashes; logcat -d -b crash | grep -c \"FATAL EXCEPTION\"
"' 2>/dev/null
