// Decode a file with FFmpeg + VA-API and copy every frame to memory the way a Codec2 component
// would have to: measure CPU and wall time for several ways of getting the picture out.
//   vatransfer FILE MODE [FOURCC]
//   MODE: gpu      frames stay on the GPU (no copy)
//         ffmpeg   av_hwframe_transfer_data (what FFmpeg does: an image per frame)
//         image    one VAImage of FOURCC (NV12, YV12, I420, P010) reused for all frames,
//                  vaGetImage + one mapping, then a copy into a separate buffer
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#include <libavutil/hwcontext.h>
#include <libavutil/hwcontext_vaapi.h>
#include <va/va.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <sys/resource.h>

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static double cpu(void) { struct rusage r; getrusage(RUSAGE_SELF, &r);
    return r.ru_utime.tv_sec + r.ru_utime.tv_usec / 1e6 + r.ru_stime.tv_sec + r.ru_stime.tv_usec / 1e6; }
static enum AVPixelFormat get_fmt(AVCodecContext *c, const enum AVPixelFormat *f) {
    for (; *f != AV_PIX_FMT_NONE; f++) if (*f == AV_PIX_FMT_VAAPI) return *f;
    fprintf(stderr, "no VAAPI format\n"); return AV_PIX_FMT_NONE; }

int main(int argc, char **argv) {
    const char *file = argv[1], *mode = argv[2];
    unsigned fourcc = 0;
    if (argc > 3) fourcc = VA_FOURCC(argv[3][0], argv[3][1], argv[3][2], argv[3][3]);
    AVFormatContext *fc = NULL;
    if (avformat_open_input(&fc, file, NULL, NULL) < 0 || avformat_find_stream_info(fc, NULL) < 0) return 1;
    const AVCodec *codec; int si = av_find_best_stream(fc, AVMEDIA_TYPE_VIDEO, -1, -1, &codec, 0);
    AVCodecContext *c = avcodec_alloc_context3(codec);
    avcodec_parameters_to_context(c, fc->streams[si]->codecpar);
    AVBufferRef *dev = NULL;
    if (av_hwdevice_ctx_create(&dev, AV_HWDEVICE_TYPE_VAAPI, "/dev/dri/renderD128", NULL, 0) < 0) { fprintf(stderr, "no device\n"); return 1; }
    c->hw_device_ctx = av_buffer_ref(dev); c->get_format = get_fmt; c->thread_count = 1;
    if (avcodec_open2(c, codec, NULL) < 0) return 1;
    VADisplay dpy = ((AVVAAPIDeviceContext *)((AVHWDeviceContext *)dev->data)->hwctx)->display;
    AVPacket *pkt = av_packet_alloc(); AVFrame *fr = av_frame_alloc(), *sw = av_frame_alloc();
    VAImage img = { .image_id = VA_INVALID_ID }; void *map = NULL; uint8_t *dst = NULL; size_t dstsize = 0;
    int frames = 0, err = 0; double t0 = now(), c0 = cpu();
    for (int eof = 0; !eof; ) {
        if (av_read_frame(fc, pkt) < 0) { eof = 1; avcodec_send_packet(c, NULL); }
        else if (pkt->stream_index != si) { av_packet_unref(pkt); continue; }
        else { avcodec_send_packet(c, pkt); av_packet_unref(pkt); }
        while (avcodec_receive_frame(c, fr) == 0) {
            frames++;
            VASurfaceID s = (VASurfaceID)(uintptr_t)fr->data[3];
            if (!strcmp(mode, "gpu")) { vaSyncSurface(dpy, s); }
            else if (!strcmp(mode, "ffmpeg")) {
                av_frame_unref(sw); if (av_hwframe_transfer_data(sw, fr, 0) < 0) err++;
            } else {
                if (img.image_id == VA_INVALID_ID) {
                    VAImageFormat f = { .fourcc = fourcc, .byte_order = VA_LSB_FIRST,
                        .bits_per_pixel = fourcc == VA_FOURCC('P','0','1','0') ? 24 : 12 };
                    VAStatus st = vaCreateImage(dpy, &f, fr->width, fr->height, &img);
                    if (st != VA_STATUS_SUCCESS) { fprintf(stderr, "vaCreateImage: %s\n", vaErrorStr(st)); return 1; }
                    dstsize = img.data_size; dst = malloc(dstsize);
                    fprintf(stderr, "image %dx%d planes %d pitches %u %u %u size %u\n", img.width, img.height,
                            img.num_planes, img.pitches[0], img.pitches[1], img.pitches[2], img.data_size);
                }
                VAStatus st = vaGetImage(dpy, s, 0, 0, fr->width, fr->height, img.image_id);
                if (st != VA_STATUS_SUCCESS) { if (!err++) fprintf(stderr, "vaGetImage: %s\n", vaErrorStr(st)); }
                if (!map && vaMapBuffer(dpy, img.buf, &map) != VA_STATUS_SUCCESS) return 1;
                if (!strcmp(mode, "image-remap")) { /* map and unmap per frame */ }
                memcpy(dst, map, dstsize);
                if (!strcmp(mode, "image-remap")) { vaUnmapBuffer(dpy, img.buf); map = NULL; }
            }
            av_frame_unref(fr);
        }
    }
    double t = now() - t0, cp = cpu() - c0;
    printf("%-12s %-5s frames %d  %.1f fps  cpu %.2f ms/frame  errors %d\n", mode, argc > 3 ? argv[3] : "", frames,
           frames / t, cp * 1000 / frames, err);
    return 0;
}
