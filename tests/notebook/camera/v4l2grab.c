/*
 * Takes pictures from a V4L2 capture device the way a camera service does (memory-mapped
 * buffers, Motion-JPEG), counts them and their rate, and writes the last one to a file.
 * For testing a webcam (or tools/vcam.py) on Android without any camera service:
 *
 *     gcc -static -O2 -o v4l2grab v4l2grab.c
 *     adb push v4l2grab /data/local/tmp/
 *     adb shell su 0 /data/local/tmp/v4l2grab /dev/video0 1280 720 90 /data/local/tmp/last.jpg
 *
 * Prints the formats the device offers first. A static x86_64 program: it runs on Android
 * as it is (root, because /dev/video* belongs to media:camera).
 */
#include <errno.h>
#include <fcntl.h>
#include <linux/videodev2.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec + t.tv_nsec / 1e9;
}

int main(int argc, char **argv) {
    if (argc < 5) {
        fprintf(stderr, "usage: %s DEVICE WIDTH HEIGHT COUNT [FILE]\n", argv[0]);
        return 2;
    }
    int width = atoi(argv[2]), height = atoi(argv[3]), count = atoi(argv[4]);
    int fd = open(argv[1], O_RDWR);
    if (fd < 0) { perror(argv[1]); return 1; }

    struct v4l2_capability cap;
    if (ioctl(fd, VIDIOC_QUERYCAP, &cap) < 0) { perror("QUERYCAP"); return 1; }
    printf("%s: %s (%s), device caps 0x%x\n", argv[1], cap.card, cap.driver, cap.device_caps);
    for (struct v4l2_fmtdesc f = {.type = V4L2_BUF_TYPE_VIDEO_CAPTURE};
         ioctl(fd, VIDIOC_ENUM_FMT, &f) == 0; f.index++) {
        printf("format %.4s:", (char *)&f.pixelformat);
        for (struct v4l2_frmsizeenum s = {.pixel_format = f.pixelformat};
             ioctl(fd, VIDIOC_ENUM_FRAMESIZES, &s) == 0; s.index++) {
            struct v4l2_frmivalenum i = {.pixel_format = f.pixelformat,
                                         .width = s.discrete.width,
                                         .height = s.discrete.height};
            if (ioctl(fd, VIDIOC_ENUM_FRAMEINTERVALS, &i) == 0)
                printf(" %ux%u@%u/%u", s.discrete.width, s.discrete.height,
                       i.discrete.denominator, i.discrete.numerator);
        }
        printf("\n");
    }
    if (count <= 0) return 0;

    struct v4l2_format fmt = {.type = V4L2_BUF_TYPE_VIDEO_CAPTURE};
    fmt.fmt.pix.width = width;
    fmt.fmt.pix.height = height;
    fmt.fmt.pix.pixelformat = V4L2_PIX_FMT_MJPEG;
    if (ioctl(fd, VIDIOC_S_FMT, &fmt) < 0) { perror("S_FMT"); return 1; }
    printf("set: %ux%u %.4s, buffer %u bytes\n", fmt.fmt.pix.width, fmt.fmt.pix.height,
           (char *)&fmt.fmt.pix.pixelformat, fmt.fmt.pix.sizeimage);

    struct v4l2_requestbuffers req = {.count = 4, .type = V4L2_BUF_TYPE_VIDEO_CAPTURE,
                                      .memory = V4L2_MEMORY_MMAP};
    if (ioctl(fd, VIDIOC_REQBUFS, &req) < 0) { perror("REQBUFS"); return 1; }
    void *map[4];
    for (unsigned i = 0; i < req.count; i++) {
        struct v4l2_buffer b = {.type = V4L2_BUF_TYPE_VIDEO_CAPTURE,
                                .memory = V4L2_MEMORY_MMAP, .index = i};
        if (ioctl(fd, VIDIOC_QUERYBUF, &b) < 0) { perror("QUERYBUF"); return 1; }
        map[i] = mmap(NULL, b.length, PROT_READ, MAP_SHARED, fd, b.m.offset);
        if (map[i] == MAP_FAILED) { perror("mmap"); return 1; }
        if (ioctl(fd, VIDIOC_QBUF, &b) < 0) { perror("QBUF"); return 1; }
    }
    int type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    if (ioctl(fd, VIDIOC_STREAMON, &type) < 0) { perror("STREAMON"); return 1; }

    double start = now(), first = 0;
    int good = 0, bad = 0, errors = 0;
    unsigned least = ~0u, most = 0;
    for (int n = 0; n < count; n++) {
        struct v4l2_buffer b = {.type = V4L2_BUF_TYPE_VIDEO_CAPTURE,
                                .memory = V4L2_MEMORY_MMAP};
        if (ioctl(fd, VIDIOC_DQBUF, &b) < 0) { perror("DQBUF"); return 1; }
        unsigned char *p = map[b.index];
        if (n == 0) first = now();
        if (b.flags & V4L2_BUF_FLAG_ERROR) errors++;
        if (b.bytesused >= 4 && p[0] == 0xFF && p[1] == 0xD8
            && p[b.bytesused - 2] == 0xFF && p[b.bytesused - 1] == 0xD9) good++;
        else bad++;
        if (b.bytesused < least) least = b.bytesused;
        if (b.bytesused > most) most = b.bytesused;
        if (n == count - 1 && argc > 5) {
            FILE *out = fopen(argv[5], "wb");
            if (out) { fwrite(p, 1, b.bytesused, out); fclose(out); }
        }
        if (ioctl(fd, VIDIOC_QBUF, &b) < 0) { perror("QBUF"); return 1; }
    }
    double end = now();
    ioctl(fd, VIDIOC_STREAMOFF, &type);
    printf("%d pictures: %d whole JPEG, %d not, %d flagged as errors, %u-%u bytes\n",
           count, good, bad, errors, least, most);
    printf("first picture after %.2f s, then %.1f pictures a second\n", first - start,
           count > 1 ? (count - 1) / (end - first) : 0.0);
    return bad || errors ? 1 : 0;
}
