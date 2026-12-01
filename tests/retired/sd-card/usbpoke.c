/* usbpoke DEVNODE MODE COUNT INTERVAL_MS
 * Sends control requests to a USB device through usbfs, the way Android does:
 *   MODE string  what UsbHostManager sends when it lists a device (libusbhost,
 *                usb_device_get_string): GET_DESCRIPTOR(string 0), then strings 1-3
 *   MODE aoap    what the car USB handler sends (AoapInterface.getProtocol):
 *                vendor request 51, device to host, 2 bytes
 * Prints how many requests succeeded and failed. Nothing is written to the device's
 * storage; these are requests on endpoint 0 only. */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <unistd.h>
#include <time.h>
#include <sys/ioctl.h>
#include <linux/usbdevice_fs.h>

static int ctrl(int fd, int type, int req, int value, int index, int len) {
    unsigned char buf[256];
    struct usbdevfs_ctrltransfer c = { type, req, value, index, len, 1000, buf };
    return ioctl(fd, USBDEVFS_CONTROL, &c);
}

int main(int argc, char **argv) {
    if (argc != 5) { fprintf(stderr, "usage: usbpoke DEVNODE string|aoap COUNT INTERVAL_MS\n"); return 2; }
    int fd = open(argv[1], O_RDWR);
    if (fd < 0) { perror(argv[1]); return 1; }
    int aoap = !strcmp(argv[2], "aoap"), count = atoi(argv[3]), ms = atoi(argv[4]);
    struct timespec ts = { ms / 1000, (ms % 1000) * 1000000L };
    long ok = 0, bad = 0;
    for (int i = 0; i < count; i++) {
        if (aoap) {
            if (ctrl(fd, 0xC0, 51, 0, 0, 2) >= 0) ok++; else bad++;
        } else {
            if (ctrl(fd, 0x80, 6, 0x0300, 0, 255) >= 0) ok++; else bad++;
            for (int id = 1; id <= 3; id++)
                if (ctrl(fd, 0x80, 6, 0x0300 | id, 0x0409, 255) >= 0) ok++; else bad++;
        }
        nanosleep(&ts, NULL);
    }
    printf("usbpoke %s: %ld requests answered, %ld failed (last errno %d)\n", argv[2], ok, bad, errno);
    return 0;
}
