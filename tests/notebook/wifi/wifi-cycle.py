#!/usr/bin/env python3
"""Exercise the notebook's Wi-Fi power saving from the PC: bursts of traffic with idle gaps
(each burst makes the driver leave its power-save state, each gap lets it enter again),
while a slow ping measures loss and delay. Prints the kernel's new Wi-Fi complaints.
   wifi-cycle.py LABEL [MINUTES]"""
import re, subprocess, sys, threading, time
S = "192.168.1.84:5555"; IP = "192.168.1.84"
label = sys.argv[1]; minutes = float(sys.argv[2]) if len(sys.argv) > 2 else 3
def sh(cmd, t=40):
    for _ in range(4):
        try:
            r = subprocess.run(["adb", "-s", S, "shell", cmd + "; echo MARK-OK"], capture_output=True, text=True, timeout=t)
            if "MARK-OK" in r.stdout: return r.stdout.replace("MARK-OK", "").strip()
        except subprocess.TimeoutExpired: pass
        for a in (["adb", "disconnect", S], ["adb", "connect", S]):
            try: subprocess.run(a, capture_output=True, timeout=45)
            except subprocess.TimeoutExpired: pass
        time.sleep(2)
    return "NO ANSWER"
COUNT = '''su 0 sh -c "dmesg | grep -c 'failed to leave lps state'; dmesg | grep -c 'failed to send h2c'; dmesg | grep -c 'Deep Power mode'; iw dev wlan0 get power_save; cat /sys/module/rtw88_core/parameters/disable_lps_deep /sys/module/rtw88_pci/parameters/disable_aspm; cat /sys/bus/pci/devices/0000:02:00.0/link/l1_aspm /sys/bus/pci/devices/0000:02:00.0/link/l1_1_aspm /sys/bus/pci/devices/0000:02:00.0/link/l1_2_aspm; iw dev wlan0 link | grep -E 'freq|signal' | tr -d '\\t' | tr '\\n' ' '"'''
before = sh(COUNT).split("\n")
png = {}
def pinger():
    r = subprocess.run(["ping", "-i", "1", "-W", "2", "-c", str(int(minutes * 60)), IP], capture_output=True, text=True)
    png["out"] = r.stdout
t = threading.Thread(target=pinger); t.start()
t0 = time.time(); bursts = 0; slow = 0
while time.time() - t0 < minutes * 60 - 6:
    b0 = time.time()
    try:
        subprocess.run(["adb", "-s", S, "exec-out", "head -c 3000000 /dev/urandom"], capture_output=True, timeout=30)
    except subprocess.TimeoutExpired:
        slow += 1
    if time.time() - b0 > 5: slow += 1
    bursts += 1
    time.sleep(7)
t.join()
after = sh(COUNT).split("\n")
m = re.search(r"(\d+) packets transmitted, (\d+) received", png.get("out", "")); r = re.search(r"= [\d.]+/([\d.]+)/([\d.]+)/", png.get("out", ""))
d = lambda i: (int(after[i]) - int(before[i])) if after[i].isdigit() and before[i].isdigit() else "?"
print(f"{label}: {minutes:g} min, {bursts} bursts ({slow} slow) | new: lps-leave {d(0)}, h2c {d(1)}, deep {d(2)} | ping {m.group(2) if m else '?'}/{m.group(1) if m else '?'} avg {r.group(1) if r else '?'} max {r.group(2) if r else '?'} ms | {' '.join(after[3:])}")
