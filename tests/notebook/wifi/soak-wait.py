#!/usr/bin/env python3
"""Wait for the end of the notebook's Wi-Fi soak: a new complaint of the driver after the
moment the setting went in, a restart of the notebook, or the target uptime.
   soak-wait.py SINCE_UPTIME TARGET_UPTIME"""
import re, subprocess, sys, time
S = "192.168.1.84:5555"
since, target = int(sys.argv[1]), int(sys.argv[2])
CMD = ('su 0 sh -c "cat /proc/sys/kernel/random/boot_id; cut -d. -f1 /proc/uptime; '
       'cat /sys/module/rtw88_core/parameters/disable_lps_deep; iw dev wlan0 get power_save; '
       "dmesg | grep -E 'failed to leave lps state|failed to send h2c|Deep Power mode' | tail -n 400\"; echo MARK-OK")
def ask():
    for _ in range(4):
        try:
            r = subprocess.run(["adb", "-s", S, "shell", CMD], capture_output=True, text=True, timeout=40)
            if "MARK-OK" in r.stdout:
                return r.stdout.replace("MARK-OK", "").strip().split("\n")
        except subprocess.TimeoutExpired:
            pass
        # A reconnect closes every adb connection to the notebook: on 2026-11-18 it cut the
        # copy of an update package at its end. Not while a copy is running.
        if subprocess.run(["pgrep", "-f", "adb.* pus[h] "], capture_output=True).returncode == 0:
            time.sleep(30)
            continue
        for a in (["adb", "disconnect", S], ["adb", "connect", S]):
            try: subprocess.run(a, capture_output=True, timeout=45)
            except subprocess.TimeoutExpired: pass
        time.sleep(3)
    return None
boot = None; silent = 0; polls = 0
while True:
    a = ask(); polls += 1
    if a is None:
        silent += 1
        if silent >= 4:
            print(f"END: the notebook did not answer for {silent} polls in a row"); break
    else:
        silent = 0
        if boot is None: boot = a[0]
        up = int(a[1])
        new = [l for l in a[4:] if (m := re.match(r"\[\s*(\d+)\.", l)) and int(m.group(1)) > since + 5]
        state = f"uptime {up} s, {(up - since) / 60:.0f} min since the setting, disable_lps_deep={a[2]}, {a[3]}"
        if a[0] != boot:
            print(f"END: the notebook was restarted ({state})"); break
        if new:
            print(f"END: {len(new)} new driver complaints ({state}); first: {new[0][:110]}; last: {new[-1][:110]}"); break
        if up >= target:
            p = subprocess.run(["ping", "-c", "20", "-i", "0.5", "-W", "2", "192.168.1.84"], capture_output=True, text=True).stdout
            m = re.search(r"(\d+) packets transmitted, (\d+) received", p)
            print(f"END: target reached with no new driver complaint ({state}); ping {m.group(2) if m else '?'}/{m.group(1) if m else '?'}; {polls} polls"); break
    time.sleep(600)
