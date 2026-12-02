#!/usr/bin/env python3
"""Did the Driver user start by itself after the last restart? (tablet's car build; reads only)

  test-user-switch.py                 the tablet on adb (TAB_SERIAL with more than one device)
  test-user-switch.py --log FILE      a saved logcat (monotonic or threadtime format)

At boot Android switches from the headless system user to the Driver (user 10). The switch is
finished, and the Driver started and unlocked, only when an activity reports idle afterwards
(ActivityTaskSupervisor.mStartingUsers). When the Driver's FallbackHome ("Android is
starting...") was already resumed and idle before the switch, no report came and the screen stayed
until something else opened: a tap, the USB debugging dialog (2026-12-02, 272 s).
patches/frameworks/base/0008 runs the idle at once in that case (debug.wm.user_switch_idle_now).

Checks, on the event log of the last boot in it (after the last boot_progress_start): the switch
to user 10; user 10 running (am_user_state_changed [10,1]) between TOLERANCE seconds before it
(the patch's idle can be logged a moment before am_switch_user) and LIMIT seconds after it; no
activity other than FallbackHome created or resumed in that time; user 10 unlocked; FallbackHome
finished. Prints only these events. On the tablet the log is read again every 3 s, for up to
WAIT seconds, until every check passes: sys.boot_completed is the system user's, and the Driver
unlocks some seconds later (2 s on 2026-12-02).
Exit code: the number of failed checks; NOT_RUN when the log could not be read.
"""
import argparse
import os
import re
import subprocess
import sys
import time

LIMIT = 30.0
TOLERANCE = 2.0
WAIT = 60.0
NOT_RUN = 100
FALLBACK = "com.android.car.settings/.FallbackHome"
PROP = "debug.wm.user_switch_idle_now"

T_MONO = re.compile(r"^\s*(\d+\.\d+)\s+\d+\s+\d+\s")
T_THREAD = re.compile(r"^(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d\.\d+)\s")
OPENED = [re.compile(r"wm_create_activity: \[\d+,\d+,\d+,([^,\]]+)"),
          re.compile(r"wm_set_resumed_activity: \[\d+,([^,\]]+)"),
          re.compile(r"wm_resume_activity: \[\d+,\d+,\d+,([^,\]]+)")]


def not_run(text):
    print("not run: " + text)
    sys.exit(NOT_RUN)


def seconds(line):
    m = T_MONO.match(line)
    if m:
        return float(m.group(1))
    m = T_THREAD.match(line)
    if m:
        mo, d, h, mi, s = m.groups()
        return ((int(mo) * 31 + int(d)) * 24 + int(h)) * 3600 + int(mi) * 60 + float(s)
    return None


def adb(serial, *args):
    cmd = ["adb"] + (["-s", serial] if serial else []) + list(args)
    try:
        r = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True,
                           errors="replace", timeout=120)
    except FileNotFoundError:
        not_run("no adb")
    except subprocess.TimeoutExpired:
        not_run(f"adb {args[0]} took more than 120 s")
    if r.returncode != 0:
        err = (r.stderr.strip().splitlines() or ["no message"])[-1]
        not_run(f"adb {args[0]} failed: " + (err.replace(serial, "SERIAL") if serial else err))
    return r.stdout.replace("\r", "")


def device_serial():
    serial = os.environ.get("TAB_SERIAL", "")
    if not serial:
        devs = [l.split()[0] for l in adb("", "devices").splitlines()[1:]
                if l.strip().endswith("device")]
        if len(devs) != 1:
            not_run(f"{len(devs)} adb devices: set TAB_SERIAL")
        serial = devs[0]
    done = adb(serial, "shell", "getprop", "sys.boot_completed").strip()
    if done != "1":
        not_run(f"sys.boot_completed is '{done}', not 1: not a completed boot (recovery?)")
    print(f"{PROP}={adb(serial, 'shell', 'getprop', PROP).strip() or '(unset)'}")
    return serial


def device_lines(serial):
    events = adb(serial, "logcat", "-d", "-b", "events", "-v", "monotonic").splitlines()
    patch = [l for l in adb(serial, "logcat", "-d", "-b", "system", "-v", "monotonic").splitlines()
             if PROP in l]
    return events, patch


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--log")
    a = ap.parse_args()
    if a.log:
        try:
            with open(a.log, errors="replace") as f:
                events = f.read().splitlines()
        except OSError as e:
            not_run(str(e))
        results = evaluate(events)
        patch = [l for l in events if PROP in l]
    else:
        serial = device_serial()
        end = time.monotonic() + WAIT
        while True:
            events, patch = device_lines(serial)
            results = evaluate(events)
            if all(good for good, _ in results) or time.monotonic() >= end:
                break
            time.sleep(3)
    for good, text in results:
        print(("ok    " if good else "FAIL  ") + text)
    for l in patch[-3:]:
        print("      patch: " + l.split(": ", 1)[-1][:160])
    return sum(0 if good else 1 for good, _ in results)


def evaluate(events):
    """The checks on one reading of the log: a list of (passed, text)."""
    starts = [i for i, l in enumerate(events) if "boot_progress_start:" in l]
    if starts:
        events = events[starts[-1]:]
    timed = [(seconds(l), l) for l in events]
    timed = [(t, l) for t, l in timed if t is not None]

    results = []

    def check(good, text):
        results.append((good, text))

    switches = [t for t, l in timed if re.search(r"am_switch_user: 10$", l)]
    if not switches:
        check(False, "no am_switch_user: 10 in the log (not a car build's boot, or the log rotated)")
        return results
    t_switch = switches[-1]
    after = [(t, l) for t, l in timed if t >= t_switch - TOLERANCE]

    def first(pattern):
        return next((t for t, l in after if re.search(pattern, l)), None)

    t_run = first(r"am_user_state_changed: \[10,1\]")
    t_unlock = first(r"am_user_state_changed: \[10,3\]")
    t_fin = first(r"wm_finish_activity: \[10,\d+,\d+," + re.escape(FALLBACK) + ",")
    check(True, "switch to user 10")
    if t_run is None:
        check(False, "user 10 never running (am_user_state_changed [10,1]) after the switch: it waits")
        return results
    others = []
    for t, l in after:
        if t > t_run:
            break
        for p in OPENED:
            m = p.search(l)
            if m and m.group(1) != FALLBACK:
                others.append((t, m.group(1)))
    delay = t_run - t_switch
    check(-TOLERANCE <= delay <= LIMIT,
          f"user 10 running {delay:.1f} s after the switch (from -{TOLERANCE:.0f} to {LIMIT:.0f} s)")
    check(not others, "nothing else opened before it" if not others else
          "user 10 running only after " + ", ".join(f"{c} opened at +{t - t_switch:.1f} s"
                                                    for t, c in others[:3]))
    check(t_unlock is not None, "user 10 unlocked" + (f" (+{t_unlock - t_switch:.1f} s)"
                                                      if t_unlock is not None else ""))
    check(t_fin is not None, "FallbackHome finished" + (f" (+{t_fin - t_switch:.1f} s)"
                                                        if t_fin is not None else ""))
    return results


if __name__ == "__main__":
    sys.exit(main())
