// Decode FILE twice, with VA-API (each frame copied out through a YV12 VAImage, mapped and
// unmapped per frame) and in software, and compare the 8-bit pictures frame by frame.
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#include <libavutil/hwcontext.h>
#include <libavutil/hwcontext_vaapi.h>
#include <libavutil/pixdesc.h>
#include <va/va.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

static enum AVPixelFormat get_fmt(AVCodecContext *c, const enum AVPixelFormat *f) {
    for (; *f != AV_PIX_FMT_NONE; f++) if (*f == AV_PIX_FMT_VAAPI) return *f;
    return AV_PIX_FMT_NONE; }

// Decodes all frames; for each frame calls out(frame index, Y, U, V planes 8-bit, w, h).
typedef struct { uint8_t **y, **u, **v; int n, w, h; } Pics;

static int decode(const char *file, int hw, Pics *p, int maxf) {
    AVFormatContext *fc = NULL;
    if (avformat_open_input(&fc, file, NULL, NULL) < 0 || avformat_find_stream_info(fc, NULL) < 0) return -1;
    const AVCodec *codec; int si = av_find_best_stream(fc, AVMEDIA_TYPE_VIDEO, -1, -1, &codec, 0);
    AVCodecContext *c = avcodec_alloc_context3(codec);
    avcodec_parameters_to_context(c, fc->streams[si]->codecpar);
    AVBufferRef *dev = NULL; VADisplay dpy = 0;
    if (hw) {
        if (av_hwdevice_ctx_create(&dev, AV_HWDEVICE_TYPE_VAAPI, NULL, NULL, 0) < 0) return -2;
        c->hw_device_ctx = av_buffer_ref(dev); c->get_format = get_fmt; c->thread_count = 1;
        dpy = ((AVVAAPIDeviceContext *)((AVHWDeviceContext *)dev->data)->hwctx)->display;
    }
    if (avcodec_open2(c, codec, NULL) < 0) return -3;
    AVPacket *pkt = av_packet_alloc(); AVFrame *fr = av_frame_alloc();
    VAImage img = { .image_id = VA_INVALID_ID };
    p->n = 0;
    for (int eof = 0; !eof && p->n < maxf; ) {
        if (av_read_frame(fc, pkt) < 0) { eof = 1; avcodec_send_packet(c, NULL); }
        else if (pkt->stream_index != si) { av_packet_unref(pkt); continue; }
        else { avcodec_send_packet(c, pkt); av_packet_unref(pkt); }
        while (p->n < maxf && avcodec_receive_frame(c, fr) == 0) {
            int w = fr->width, h = fr->height, i = p->n++;
            p->w = w; p->h = h;
            p->y[i] = malloc(w * h); p->u[i] = malloc(w * h / 4); p->v[i] = malloc(w * h / 4);
            if (hw) {
                if (img.image_id == VA_INVALID_ID) {
                    VAImageFormat f = { .fourcc = VA_FOURCC_YV12, .byte_order = VA_LSB_FIRST, .bits_per_pixel = 12 };
                    if (vaCreateImage(dpy, &f, w, h, &img) != VA_STATUS_SUCCESS) return -4;
                }
                VASurfaceID s = (VASurfaceID)(uintptr_t)fr->data[3];
                if (vaGetImage(dpy, s, 0, 0, w, h, img.image_id) != VA_STATUS_SUCCESS) return -5;
                uint8_t *m; if (vaMapBuffer(dpy, img.buf, (void **)&m) != VA_STATUS_SUCCESS) return -6;
                for (int r = 0; r < h; r++) memcpy(p->y[i] + r * w, m + img.offsets[0] + r * img.pitches[0], w);
                for (int r = 0; r < h / 2; r++) {   // YV12: plane 1 is V, plane 2 is U
                    memcpy(p->v[i] + r * w / 2, m + img.offsets[1] + r * img.pitches[1], w / 2);
                    memcpy(p->u[i] + r * w / 2, m + img.offsets[2] + r * img.pitches[2], w / 2);
                }
                vaUnmapBuffer(dpy, img.buf);
            } else {
                int hi = av_pix_fmt_desc_get(fr->format)->comp[0].depth > 8;
                for (int pl = 0; pl < 3; pl++) {
                    int pw = pl ? w / 2 : w, ph = pl ? h / 2 : h;
                    uint8_t *d = pl == 0 ? p->y[i] : pl == 1 ? p->u[i] : p->v[i];
                    for (int r = 0; r < ph; r++) for (int x = 0; x < pw; x++)
                        d[r * pw + x] = hi ? (uint8_t)FFMIN(255, (((uint16_t *)(fr->data[pl] + r * fr->linesize[pl]))[x] + 2) >> 2)
                                           : fr->data[pl][r * fr->linesize[pl] + x];
                }
            }
            av_frame_unref(fr);
        }
    }
    return p->n;
}

int main(int argc, char **argv) {
    int maxf = argc > 2 ? atoi(argv[2]) : 60;
    Pics a = { calloc(maxf, 8), calloc(maxf, 8), calloc(maxf, 8) }, b = { calloc(maxf, 8), calloc(maxf, 8), calloc(maxf, 8) };
    int na = decode(argv[1], 1, &a, maxf), nb = decode(argv[1], 0, &b, maxf);
    printf("%s: hw %d frames, sw %d frames, %dx%d\n", argv[1], na, nb, a.w, a.h);
    if (na <= 0 || nb <= 0) return 1;
    int n = na < nb ? na : nb; double worst = 1e9; int maxd = 0;
    for (int i = 0; i < n; i++) {
        double se = 0; long cnt = 0;
        uint8_t *pa[3] = { a.y[i], a.u[i], a.v[i] }, *pb[3] = { b.y[i], b.u[i], b.v[i] };
        for (int pl = 0; pl < 3; pl++) { long sz = pl ? a.w * a.h / 4 : a.w * a.h;
            for (long k = 0; k < sz; k++) { int d = pa[pl][k] - pb[pl][k]; se += d * d; if (abs(d) > maxd) maxd = abs(d); }
            cnt += sz; }
        double psnr = se == 0 ? 99 : 10 * log10(255.0 * 255.0 * cnt / se);
        if (psnr < worst) worst = psnr;
    }
    printf("  compared %d frames: worst PSNR %.1f dB (99 = identical), largest difference %d\n", n, worst, maxd);
    return 0;
}
