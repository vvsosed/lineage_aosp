"""A mouse for the VM (or any Android over adb): a uinput device made with Android's `uinput`
tool. Its events take the path of a real mouse: kernel input device, InputReader's cursor
mapper, the pointer on the screen, the dispatcher, the window under the pointer.
"""
import json
import re
import subprocess
import time


class Mouse:
    def __init__(self, serial="localhost:5555"):
        self.serial = serial
        self.proc = subprocess.Popen(["adb", "-s", serial, "shell", "uinput", "-"],
                                     stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                                     stderr=subprocess.DEVNULL, text=True)
        self._send({
            "id": 1, "command": "register", "name": "Wheel Test Mouse", "vid": 0x46d,
            "pid": 0xc077, "bus": "usb",
            "configuration": [
                {"type": "UI_SET_EVBIT", "data": ["EV_KEY", "EV_REL"]},
                {"type": "UI_SET_KEYBIT", "data": ["BTN_LEFT", "BTN_RIGHT", "BTN_MIDDLE"]},
                {"type": "UI_SET_RELBIT", "data": ["REL_X", "REL_Y", "REL_WHEEL",
                                                   "REL_WHEEL_HI_RES"]},
            ],
        })
        time.sleep(2.5)

    def _send(self, obj):
        self.proc.stdin.write(json.dumps(obj) + "\n")
        self.proc.stdin.flush()

    def _inject(self, events):
        self._send({"id": 1, "command": "updateTimeBase"})
        self._send({"id": 1, "command": "inject", "events": events})

    def sh(self, cmd, timeout=30):
        return subprocess.run(["adb", "-s", self.serial, "shell", cmd], capture_output=True,
                              text=True, timeout=timeout).stdout

    def position(self):
        out = self.sh("dumpsys input")
        m = re.search(r"Wheel Test Mouse.*?\n", out)
        pos = re.findall(r"[Pp]osition[=: ]+\(?(-?[0-9.]+)[, ]+(-?[0-9.]+)", out)
        return [(float(a), float(b)) for a, b in pos], bool(m)

    def move(self, dx, dy):
        """Relative movement in small steps (large ones are accelerated by Android)."""
        while dx or dy:
            sx = max(-4, min(4, dx))
            sy = max(-4, min(4, dy))
            self._inject(["EV_REL", "REL_X", sx, "EV_REL", "REL_Y", sy, "EV_SYN", "SYN_REPORT", 0])
            dx -= sx
            dy -= sy
            time.sleep(0.004)

    def wheel(self, notches, gap=0.03):
        """Whole notches, one event each, like a wheel with detents."""
        step = 1 if notches > 0 else -1
        for _ in range(abs(int(notches))):
            self._inject(["EV_REL", "REL_WHEEL", step, "EV_REL", "REL_WHEEL_HI_RES", 120 * step,
                          "EV_SYN", "SYN_REPORT", 0])
            time.sleep(gap)

    def click(self):
        self._inject(["EV_KEY", "BTN_LEFT", 1, "EV_SYN", "SYN_REPORT", 0])
        time.sleep(0.05)
        self._inject(["EV_KEY", "BTN_LEFT", 0, "EV_SYN", "SYN_REPORT", 0])

    def close(self):
        try:
            self.proc.stdin.close()
            self.proc.wait(timeout=5)
        except Exception:
            self.proc.kill()
