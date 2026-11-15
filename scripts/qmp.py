#!/usr/bin/env python3
"""Minimal QMP client for the VM started by vm-run.sh.

  qmp.py status                    VM run state
  qmp.py screenshot FILE.png       save what the VM's screen shows. Works in the firmware and
                                   in GRUB; once Android draws with the GPU, QEMU answers
                                   "no surface": use adb exec-out screencap -p > FILE.png
  qmp.py key KEY [KEY ...]         press keys one after another, e.g.: key down down ret
                                   a combination is written with '+': key ctrl+alt+f2
  qmp.py powerdown                 ACPI power button. Android treats it as a short press
                                   (screen off or on); to shut down: adb shell reboot -p
  qmp.py quit                      stop QEMU immediately
  qmp.py raw '{"execute": ...}'    send any QMP command

The socket is $VM_DIR/qmp.sock. VM_DIR defaults to ~/aosp/vm, or to ~/aosp/vm-car
when AOSP_DEVICE=virtio_x86_64_car is set (the same rule as scripts/env.sh).
"""
import json
import os
import socket
import sys
import time


def sock_path():
    vm_dir = os.environ.get("VM_DIR")
    if not vm_dir:
        work = os.environ.get("AOSP_WORK") or os.path.expanduser("~/aosp")
        device = os.environ.get("AOSP_DEVICE", "")
        prefix = "virtio_x86_64_"
        name = "vm-" + device[len(prefix):] if device.startswith(prefix) else "vm"
        vm_dir = os.path.join(work, name)
    return os.path.join(vm_dir, "qmp.sock")


class Qmp:
    def __init__(self, path):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(30)
        self.sock.connect(path)
        self.file = self.sock.makefile("rw")
        json.loads(self.file.readline())  # greeting
        self.cmd("qmp_capabilities")

    def cmd(self, name, **arguments):
        msg = {"execute": name}
        if arguments:
            msg["arguments"] = arguments
        return self.raw(msg)

    def raw(self, msg):
        self.file.write(json.dumps(msg) + "\n")
        self.file.flush()
        while True:
            line = self.file.readline()
            if not line:
                raise SystemExit("QMP connection closed")
            reply = json.loads(line)
            if "return" in reply:
                return reply["return"]
            if "error" in reply:
                raise SystemExit(f"QMP error: {reply['error'].get('desc', reply['error'])}")
            # anything else is an asynchronous event; skip it


def main(argv):
    if len(argv) < 2 or argv[1] in ("-h", "--help"):
        print(__doc__)
        return 0
    action, args = argv[1], argv[2:]
    path = sock_path()
    if not os.path.exists(path):
        raise SystemExit(f"no QMP socket at {path}; is the VM running?")
    qmp = Qmp(path)

    if action == "status":
        print(json.dumps(qmp.cmd("query-status")))
    elif action == "screenshot":
        if len(args) != 1:
            raise SystemExit("usage: qmp.py screenshot FILE.png")
        out = os.path.abspath(args[0])
        qmp.cmd("screendump", filename=out, format="png")
        print(out)
    elif action == "key":
        if not args:
            raise SystemExit("usage: qmp.py key KEY [KEY ...]")
        for combo in args:
            keys = [{"type": "qcode", "data": k} for k in combo.split("+")]
            qmp.cmd("send-key", keys=keys)
            time.sleep(0.4)
    elif action == "powerdown":
        qmp.cmd("system_powerdown")
    elif action == "quit":
        try:
            qmp.cmd("quit")
        except SystemExit:
            pass
    elif action == "raw":
        print(json.dumps(qmp.raw(json.loads(args[0]))))
    else:
        raise SystemExit(f"unknown action: {action}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
