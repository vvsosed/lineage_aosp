#!/bin/bash
# After the update with the Recorder built in: what does the running notebook say? Reads only;
# opens nothing and records nothing.
#   verify-notebook.sh [ADDRESS]      (192.168.1.84 by default)
S="${1:-192.168.1.84}:5555"
P=org.lineageos.recorder
adb -s "$S" shell 'su 0 sh -c "
echo == build; getprop ro.build.date; getprop ro.build.version.incremental; getprop ro.boot.slot_suffix; cut -d. -f1 /proc/uptime; grep -o -E \"BOOT_IMAGE=[^ ]+\" /proc/cmdline
echo == parsed-package cache; ls -l /data/system/package_cache/
echo == Recorder; dumpsys package '$P' | grep -E \"codePath=|versionCode=|flags=.*SYSTEM\" | sort -u
pm path '$P'
echo == its permissions; dumpsys package '$P' | grep -E \"User 10:|(RECORD_AUDIO|READ_PHONE_STATE|POST_NOTIFICATIONS|ACCESS_FINE_LOCATION): granted\" | sed -n \"/User 10:/,\\\$p\" | cut -c1-120
echo == default permissions file; ls /product/etc/default-permissions/
echo == who opens a recording; cmd package resolve-activity --user 10 --brief -a android.intent.action.VIEW -t \"audio/*\" -d content://media/external/audio/media/1 | tail -n 1
cmd package query-activities --user 10 -a android.intent.action.VIEW -t \"audio/*\" -d content://media/external/audio/media/1 | grep -E \"priority=|name=com\" | paste - -
echo == recordings of user 10; content query --user 10 --uri content://media/external/audio/media --projection _display_name:duration:_size 2>&1 | grep -c Row
echo == microphone; dumpsys media.audio_policy | grep -E \"Built-In Mic\" | head -n 1
echo == earlier fixes; getprop vendor.hwc.drm.min_display_brightness; settings get --user 10 system screen_off_timeout; cat /sys/module/rtw88_core/parameters/disable_lps_deep
dumpsys battery | grep -E \"AC powered|level:\"; dumpsys window policy | grep -o -E \"mShortPressOnPowerBehavior=[A-Z_]+\"
echo == crashes; logcat -d -b crash | grep -c \"FATAL EXCEPTION\"
"' 2>/dev/null | tr -d '\r'
