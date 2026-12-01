#!/usr/bin/env python3
"""A USB webcam made of software, for a QEMU guest.

The VM has no camera, and handing it the PC's webcam needs root. This program is the
device end of QEMU's USB redirection (the "usbredir" protocol, /usr/include/usbredirproto.h):
QEMU gets a "usb-redir" device whose character device is a Unix socket, this program
connects to the socket, and the guest sees a USB video class (UVC 1.0) camera plugged in.
The guest's uvcvideo driver makes /dev/video0 of it, as it does of a real webcam.

    scripts/vm-run.sh ... -- \\
        -chardev socket,id=vcam,path=$VM_DIR/vcam.sock,server=on,wait=off \\
        -device usb-redir,chardev=vcam,id=vcam,bus=xhci.0
    vcam.py $VM_DIR/vcam.sock            # plugs the camera in; Ctrl-C or kill unplugs it

The camera offers what the notebook's webcam (05c8:03c9) offers in Motion-JPEG: 640x480,
160x120, 320x240 and 1280x720 at 30 pictures a second. The pictures are a test pattern:
eight colour bars, a black band with "vcam WIDTHxHEIGHT #NN" (NN counts 00-29) and a white
square that crosses the bottom once a second. Pictures go over a bulk endpoint, one UVC
payload (2 header bytes and up to 16382 of the picture) per transfer the guest asks for.

Needs the Python module PIL (Pillow) for the pictures. No root.
"""
import argparse
import collections
import io
import select
import socket
import struct
import sys
import time

# Packet types (enum in usbredirproto.h)
HELLO, DEVICE_CONNECT, DEVICE_DISCONNECT, RESET, INTERFACE_INFO, EP_INFO = range(6)
SET_CONFIGURATION, GET_CONFIGURATION, CONFIGURATION_STATUS = 6, 7, 8
SET_ALT_SETTING, GET_ALT_SETTING, ALT_SETTING_STATUS = 9, 10, 11
CANCEL_DATA_PACKET = 21
CONTROL_PACKET, BULK_PACKET = 100, 101
NAMES = {0: "hello", 3: "reset", 6: "set_configuration", 7: "get_configuration",
         9: "set_alt_setting", 10: "get_alt_setting", 21: "cancel", 100: "control", 101: "bulk"}
ST_SUCCESS, ST_CANCELLED, ST_STALL = 0, 1, 4
# Capabilities this end has. QEMU attaches a redirected device to an xHCI controller only
# when the other end has the last three ("usb-redir-host lacks capabilities needed for use
# with XHCI" otherwise). With "64-bit ids" a packet header is type, length (32 bits each)
# and a 64-bit id, except for the hello packets, which are sent before either end knows the
# other's capabilities and have a 32-bit id; with "32-bit bulk length" a bulk header has
# two more bytes, the upper half of the length.
CAP_CONNECT_DEVICE_VERSION, CAP_EP_INFO_MAX_PACKET_SIZE = 1, 4
CAP_64BITS_IDS, CAP_32BITS_BULK_LENGTH = 5, 6
NEEDED = [CAP_CONNECT_DEVICE_VERSION, CAP_EP_INFO_MAX_PACKET_SIZE, CAP_64BITS_IDS,
          CAP_32BITS_BULK_LENGTH]
OUR_CAPS = sum(1 << cap for cap in NEEDED)
BULK = "<BBHIH"                    # endpoint, status, length, stream id, upper length

VID, PID = 0x1209, 0x0001          # pid.codes test id
EP_IN = 0x81
FRAMES = [(640, 480), (160, 120), (320, 240), (1280, 720)]   # order of the notebook's webcam
INTERVAL = 333333                  # 100 ns units: 30 pictures a second
MAX_PAYLOAD = 16384                # the driver's bulk transfers are at most 32 x 512 bytes
PROBE = "<HBBIHHHHHII"             # UVC 1.0 video probe and commit control, 26 bytes


def descriptors():
    """Device descriptor, configuration descriptor and strings of the camera."""
    device = struct.pack("<BBHBBBBHHHBBBB", 18, 1, 0x0200, 0xEF, 2, 1, 64, VID, PID, 0x0100,
                         1, 2, 0, 1)
    iad = bytes([8, 0x0B, 0, 2, 0x0E, 0x03, 0x00, 2])
    vc_if = bytes([9, 4, 0, 0, 0, 0x0E, 0x01, 0x00, 2])
    camera = struct.pack("<BBBBHBBHHHB3s", 18, 0x24, 2, 1, 0x0201, 0, 0, 0, 0, 0, 3, b"\0\0\0")
    output = struct.pack("<BBBBHBBB", 9, 0x24, 3, 2, 0x0101, 0, 1, 0)
    vc_header = struct.pack("<BBBHHIBB", 13, 0x24, 1, 0x0100, 13 + len(camera) + len(output),
                            48000000, 1, 1)
    vs_if = bytes([9, 4, 1, 0, 1, 0x0E, 0x02, 0x00, 0])
    fmt = bytes([11, 0x24, 6, 1, len(FRAMES), 1, 1, 0, 0, 0, 0])
    frames = b"".join(
        struct.pack("<BBBBBHHIIIIBI", 30, 0x24, 7, i + 1, 0, w, h, w * h * 2, w * h * 16 * 30,
                    w * h * 2, INTERVAL, 1, INTERVAL)
        for i, (w, h) in enumerate(FRAMES))
    colour = bytes([6, 0x24, 0x0D, 1, 1, 4])
    vs_header = struct.pack("<BBBBHBBBBBBBB", 14, 0x24, 1, 1,
                            14 + len(fmt) + len(frames) + len(colour),
                            EP_IN, 0, 2, 0, 0, 0, 1, 0)
    endpoint = struct.pack("<BBBBHB", 7, 5, EP_IN, 0x02, 512, 0)
    body = (iad + vc_if + vc_header + camera + output
            + vs_if + vs_header + fmt + frames + colour + endpoint)
    config = struct.pack("<BBHBBBBB", 9, 2, 9 + len(body), 2, 1, 0, 0x80, 50) + body

    def string(text):
        raw = text.encode("utf-16-le")
        return bytes([2 + len(raw), 3]) + raw
    strings = {0: bytes([4, 3, 0x09, 0x04]), 1: string("lineage_aosp test tools"),
               2: string("Software webcam (vcam.py)")}
    return device, config, strings


def make_pictures(w, h, count=30):
    """The test pattern, as COUNT JPEG pictures (4:2:2, as webcams send)."""
    from PIL import Image, ImageDraw, ImageFont
    bars = [(255, 255, 255), (255, 255, 0), (0, 255, 255), (0, 255, 0),
            (255, 0, 255), (255, 0, 0), (0, 0, 255), (16, 16, 16)]
    base = Image.new("RGB", (w, h))
    draw = ImageDraw.Draw(base)
    for i, colour in enumerate(bars):
        draw.rectangle([i * w // 8, 0, (i + 1) * w // 8 - 1, h - 1], fill=colour)
    font = ImageFont.load_default(size=max(10, h // 10))
    out = []
    for k in range(count):
        image = base.copy()
        draw = ImageDraw.Draw(image)
        side = h // 6
        x = (w - side) * k // (count - 1)
        y = h - side - h // 20
        draw.rectangle([x, y, x + side, y + side], fill=(255, 255, 255), outline=(0, 0, 0),
                       width=max(1, h // 120))
        draw.rectangle([0, h // 3, w, h // 3 + h // 7], fill=(0, 0, 0))
        draw.text((w // 40, h // 3 + h // 80), f"vcam {w}x{h} #{k:02d}", fill=(255, 255, 255),
                  font=font)
        data = io.BytesIO()
        image.save(data, "JPEG", quality=80, subsampling=1)
        out.append(data.getvalue())
    return out


class Camera:
    def __init__(self, sock, verbose):
        self.sock = sock
        self.verbose = verbose
        self.wide = False              # 64-bit ids: after the hello packets
        self.device, self.config, self.strings = descriptors()
        self.configuration = 0
        self.announced = False
        self.probe = (1, 1)            # format index, frame index
        self.pictures = {}             # frame index -> list of JPEG pictures
        self.active = None             # pictures of the committed frame size
        self.pending = collections.deque()   # (id, length) of bulk transfers the guest waits for
        self.current = None            # picture being sent
        self.position = 0
        self.fid = 0
        self.number = 0
        self.sent = 0
        self.next_time = 0.0
        self.last_report = time.monotonic()

    def log(self, text):
        print(f"{time.strftime('%H:%M:%S')} {text}", flush=True)

    def send(self, kind, ident, header=b"", data=b""):
        head = struct.pack("<IIQ" if self.wide else "<III", kind, len(header) + len(data),
                           ident)
        self.sock.sendall(head + header + data)

    # ---- what the guest is told about the device -------------------------------------

    def send_layout(self):
        """Endpoint and interface tables (index of an endpoint: number, plus 16 for IN)."""
        kinds = [255] * 32             # 255: no such endpoint
        kinds[0] = kinds[16] = 0       # control
        kinds[16 + 1] = 2              # bulk IN 1
        interface = [0] * 32
        interface[16 + 1] = 1
        packet = [0] * 32
        packet[0] = packet[16] = 64
        packet[16 + 1] = 512
        self.send(EP_INFO, 0, bytes(kinds) + bytes(32) + bytes(interface)
                  + struct.pack("<32H", *packet))
        numbers = [0, 1] + [0] * 30
        classes = [0x0E, 0x0E] + [0] * 30
        subclasses = [1, 2] + [0] * 30
        self.send(INTERFACE_INFO, 0, struct.pack("<I", 2) + bytes(numbers) + bytes(classes)
                  + bytes(subclasses) + bytes(32))

    def announce(self):
        self.send_layout()
        self.send(DEVICE_CONNECT, 0, struct.pack("<BBBBHHH", 2, 0xEF, 2, 1, VID, PID, 0x0100))
        self.announced = True
        self.log("camera plugged in (high speed, %04x:%04x)" % (VID, PID))

    # ---- control requests ------------------------------------------------------------

    def probe_block(self, frame):
        w, h = FRAMES[frame - 1]
        return struct.pack(PROBE, 0, 1, frame, INTERVAL, 0, 0, 0, 0, 0, w * h * 2, MAX_PAYLOAD)

    def control(self, request_type, request, value, index, length, data):
        """Returns (status, data for the guest)."""
        kind = request_type & 0x60
        if kind == 0x00:                                   # standard request
            if request == 6 and request_type == 0x80:      # GET_DESCRIPTOR
                what, which = value >> 8, value & 0xFF
                if what == 1:
                    return ST_SUCCESS, self.device
                if what == 2:
                    return ST_SUCCESS, self.config
                if what == 3 and which in self.strings:
                    return ST_SUCCESS, self.strings[which]
                return ST_STALL, b""                       # no other-speed, no BOS
            if request == 0:                               # GET_STATUS
                return ST_SUCCESS, b"\0\0"
            if request in (1, 3):                          # CLEAR_FEATURE, SET_FEATURE
                return ST_SUCCESS, b""
            return ST_STALL, b""
        if kind == 0x20 and (index & 0xFF) == 1 and (index >> 8) == 0:
            selector = value >> 8                          # 1 probe, 2 commit
            if selector not in (1, 2):
                return ST_STALL, b""
            if request == 0x01:                            # SET_CUR
                frame = data[3] if len(data) >= 4 and 1 <= data[3] <= len(FRAMES) else 1
                self.probe = (1, frame)
                if selector == 2:
                    self.start(frame)
                return ST_SUCCESS, b""
            if request in (0x81, 0x82, 0x83):              # GET_CUR, GET_MIN, GET_MAX
                return ST_SUCCESS, self.probe_block(self.probe[1])
            if request == 0x87:                            # GET_DEF
                return ST_SUCCESS, self.probe_block(1)
            if request == 0x85:                            # GET_LEN
                return ST_SUCCESS, struct.pack("<H", struct.calcsize(PROBE))
            if request == 0x86:                            # GET_INFO: get and set
                return ST_SUCCESS, b"\x03"
        return ST_STALL, b""

    def start(self, frame):
        w, h = FRAMES[frame - 1]
        if frame not in self.pictures:
            self.pictures[frame] = make_pictures(w, h)
        self.active = self.pictures[frame]
        self.current = None
        self.next_time = time.monotonic()
        sizes = [len(p) for p in self.active]
        self.log(f"stream committed: {w}x{h}, pictures of {min(sizes)}-{max(sizes)} bytes")

    # ---- pictures ----------------------------------------------------------------------

    def pump(self):
        """Answers waiting bulk transfers: one payload each, a new picture every 1/30 s."""
        if self.active is None and self.pending:
            self.start(self.probe[1])
        while self.pending:
            if self.current is None:
                now = time.monotonic()
                if now < self.next_time:
                    return
                self.current = self.active[self.number % len(self.active)]
                self.position = 0
                self.number += 1
                self.fid ^= 1
                self.next_time = max(self.next_time + INTERVAL / 1e7, now - INTERVAL / 1e7)
            ident, wanted = self.pending.popleft()
            room = min(wanted, MAX_PAYLOAD) - 2
            chunk = self.current[self.position:self.position + room]
            self.position += len(chunk)
            last = self.position >= len(self.current)
            data = bytes([2, 0x80 | self.fid | (0x02 if last else 0)]) + chunk
            self.send(BULK_PACKET, ident, struct.pack(BULK, EP_IN, ST_SUCCESS, len(data), 0, 0),
                      data)
            if last:
                self.current = None
                self.sent += 1
        now = time.monotonic()
        if now - self.last_report >= 5:
            self.log(f"pictures sent so far: {self.sent}")
            self.last_report = now

    # ---- packets from QEMU -------------------------------------------------------------

    def handle(self, kind, ident, body):
        if self.verbose and kind not in (BULK_PACKET,):
            self.log(f"<- {NAMES.get(kind, kind)} id={ident} {body[:16].hex()}")
        if kind == HELLO:
            caps = struct.unpack_from("<I", body, 64)[0] if len(body) >= 68 else 0
            version = body[:64].split(b"\0")[0].decode("latin1")
            self.log(f"connected to {version}, capabilities 0x{caps:x}")
            if any(not caps & (1 << cap) for cap in NEEDED):
                sys.exit("the other end lacks a capability this program relies on")
            self.wide = True
            if not self.announced:
                self.announce()
        elif kind == RESET:
            self.pending.clear()
            self.current = None
        elif kind == SET_CONFIGURATION:
            self.configuration = body[0]
            self.send_layout()
            self.send(CONFIGURATION_STATUS, ident, bytes([ST_SUCCESS, self.configuration]))
        elif kind == GET_CONFIGURATION:
            self.send(CONFIGURATION_STATUS, ident, bytes([ST_SUCCESS, self.configuration]))
        elif kind == SET_ALT_SETTING:
            status = ST_SUCCESS if body[1] == 0 else ST_STALL
            self.send(ALT_SETTING_STATUS, ident, bytes([status, body[0], body[1]]))
        elif kind == GET_ALT_SETTING:
            self.send(ALT_SETTING_STATUS, ident, bytes([ST_SUCCESS, body[0], 0]))
        elif kind == CONTROL_PACKET:
            endpoint, request, request_type, _, value, index, length = \
                struct.unpack_from("<BBBBHHH", body)
            status, out = self.control(request_type, request, value, index, length, body[10:])
            if self.verbose:
                self.log(f"   control type={request_type:02x} req={request:02x} "
                         f"value={value:04x} index={index:04x} len={length} "
                         f"-> status {status}, {len(out)} bytes")
            if request_type & 0x80:
                out = out[:length]
                self.send(CONTROL_PACKET, ident,
                          struct.pack("<BBBBHHH", endpoint, request, request_type, status,
                                      value, index, len(out)), out)
            else:
                self.send(CONTROL_PACKET, ident,
                          struct.pack("<BBBBHHH", endpoint, request, request_type, status,
                                      value, index, length if status == ST_SUCCESS else 0))
        elif kind == BULK_PACKET:
            endpoint, _, length, _, upper = struct.unpack_from(BULK, body)
            if endpoint == EP_IN:
                self.pending.append((ident, length | upper << 16))
            else:
                self.send(BULK_PACKET, ident, struct.pack(BULK, endpoint, ST_STALL, 0, 0, 0))
        elif kind == CANCEL_DATA_PACKET:
            before = len(self.pending)
            self.pending = collections.deque(p for p in self.pending if p[0] != ident)
            if len(self.pending) != before:
                self.send(BULK_PACKET, ident, struct.pack(BULK, EP_IN, ST_CANCELLED, 0, 0, 0))

    def run(self):
        hello = b"vcam.py 1 (usbredir 0.7)".ljust(64, b"\0") + struct.pack("<I", OUR_CAPS)
        self.send(HELLO, 0, hello)
        buffer = b""
        while True:
            timeout = None
            if self.pending:
                timeout = max(0.0, self.next_time - time.monotonic()) if self.current is None \
                    else 0.0
            readable, _, _ = select.select([self.sock], [], [], timeout)
            if readable:
                data = self.sock.recv(1 << 16)
                if not data:
                    self.log("QEMU closed the connection")
                    return
                buffer += data
                while True:
                    head = 16 if self.wide else 12
                    if len(buffer) < head:
                        break
                    kind, length, ident = struct.unpack_from("<IIQ" if self.wide else "<III",
                                                             buffer)
                    if len(buffer) < head + length:
                        break
                    body, buffer = buffer[head:head + length], buffer[head + length:]
                    self.handle(kind, ident, body)
            self.pump()


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("socket", help="the Unix socket of QEMU's usb-redir character device")
    parser.add_argument("-v", "--verbose", action="store_true",
                        help="print every request of the guest except the picture transfers")
    args = parser.parse_args()
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    sock.connect(args.socket)
    camera = Camera(sock, args.verbose)
    try:
        camera.run()
    except KeyboardInterrupt:
        pass
    finally:
        print(f"pictures sent: {camera.sent}", flush=True)
        sock.close()


if __name__ == "__main__":
    main()
