// The codec service's path outside the service, for the notebook:
//   c2path BASE_POLICY EXT_POLICY CLIP...      (BASE_POLICY "-": no seccomp filter)
// 1. The seccomp filter as android::SetUpMinijail sets it (same libminijail calls, same order).
// 2. ffmpeg_vaapi_can_decode for the store's codecs (the probe of listComponents).
// 3. Per clip: a decoder set up like C2FFMPEGVideoDecodeComponent (ffmpeg_hwaccel_init,
//    ffmpeg_hwaccel_get_frame, ffmpeg_vaapi_copy_yv12 into a YV12 buffer with padded
//    strides), timed; then the same clip in plain software, and the two compared.
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#include <libavutil/pixdesc.h>
#include <libminijail.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <time.h>
#include <unistd.h>
#include "ffmpeg_hwaccel.h"
#include "ffmpeg_vaapi.h"

static char* slurp(const char* p) {
    FILE* f = fopen(p, "r"); if (!f) { perror(p); exit(2); }
    static char buf[1 << 16]; size_t n = fread(buf, 1, sizeof(buf) - 1, f); buf[n] = 0; fclose(f);
    return strdup(buf);
}
static void jail(const char* base, const char* ext) {
    char* b = slurp(base); char* e = slurp(ext);
    int fd[2]; if (pipe(fd)) exit(2);
    dprintf(fd[1], "%s\n%s", b, e); close(fd[1]);
    struct minijail* j = minijail_new();
    minijail_no_new_privs(j);
    minijail_log_seccomp_filter_failures(j);
    minijail_use_seccomp_filter(j);
    minijail_parse_seccomp_filters_from_fd(j, fd[0]);
    minijail_enter(j);
    printf("seccomp filter set (%s + %s)\n", base, ext);
}
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static double cpu(void) { struct rusage r; getrusage(RUSAGE_SELF, &r);
    return r.ru_utime.tv_sec + r.ru_utime.tv_usec / 1e6 + r.ru_stime.tv_sec + r.ru_stime.tv_usec / 1e6; }

#define MAXF 24
typedef struct { uint8_t* p[MAXF][3]; int n, total, w, h; } Pics;

// hw = 1: the component's way; 0: software, frames converted to 8 bits like the component's sws.
static int decode(const char* file, int hw, Pics* out, double* fps, double* ms) {
    AVFormatContext* fc = NULL;
    if (avformat_open_input(&fc, file, NULL, NULL) < 0 || avformat_find_stream_info(fc, NULL) < 0) return -1;
    const AVCodec* codec; int si = av_find_best_stream(fc, AVMEDIA_TYPE_VIDEO, -1, -1, &codec, 0);
    AVCodecContext* c = avcodec_alloc_context3(codec);
    avcodec_parameters_to_context(c, fc->streams[si]->codecpar);
    if (hw) ffmpeg_hwaccel_init(c);
    if (avcodec_open2(c, codec, NULL) < 0) return -2;
    FFmpegVaapiCopy* cp = ffmpeg_vaapi_copy_alloc();
    AVPacket* pkt = av_packet_alloc(); AVFrame* fr = av_frame_alloc();
    int vaapi_frames = 0; out->n = 0; out->total = 0;
    double t0 = now(), c0 = cpu();
    for (int eof = 0; !eof; ) {
        if (av_read_frame(fc, pkt) < 0) { eof = 1; avcodec_send_packet(c, NULL); }
        else if (pkt->stream_index != si) { av_packet_unref(pkt); continue; }
        else { avcodec_send_packet(c, pkt); av_packet_unref(pkt); }
        while (avcodec_receive_frame(c, fr) == 0) {
            if (hw && ffmpeg_hwaccel_get_frame(c, fr) < 0) return -3;
            int w = fr->width, h = fr->height, ys = (w + 63) & ~63, cs = ((w / 2) + 31) & ~31;
            uint8_t* y = malloc(ys * h), *u = malloc(cs * h / 2), *v = malloc(cs * h / 2);
            if (fr->format == AV_PIX_FMT_VAAPI) {
                vaapi_frames++;
                if (ffmpeg_vaapi_copy_yv12(cp, fr, y, ys, u, cs, v, cs) < 0) return -4;
            } else {
                int hi = av_pix_fmt_desc_get(fr->format)->comp[0].depth > 8;
                uint8_t* d[3] = { y, u, v }; int st[3] = { ys, cs, cs };
                for (int pl = 0; pl < 3; pl++) for (int r = 0; r < (pl ? h / 2 : h); r++)
                    for (int x = 0; x < (pl ? w / 2 : w); x++)
                        d[pl][r * st[pl] + x] = hi ? (uint8_t)FFMIN(255, (((uint16_t*)(fr->data[pl] + r * fr->linesize[pl]))[x] + 2) >> 2)
                                                   : fr->data[pl][r * fr->linesize[pl] + x];
            }
            out->total++;
            if (out->n < MAXF) { out->p[out->n][0] = y; out->p[out->n][1] = u; out->p[out->n][2] = v; out->n++; out->w = w; out->h = h; }
            else { free(y); free(u); free(v); }
            av_frame_unref(fr);
        }
    }
    *fps = out->total / (now() - t0); *ms = (cpu() - c0) * 1000 / (out->total ? out->total : 1);
    ffmpeg_vaapi_copy_free(&cp);
    avcodec_free_context(&c); avformat_close_input(&fc);
    return vaapi_frames;
}

int main(int argc, char** argv) {
    if (strcmp(argv[1], "-")) jail(argv[1], argv[2]);
    static const struct { enum AVCodecID id; const char* n; } ids[] = {
        { AV_CODEC_ID_H264, "h264" }, { AV_CODEC_ID_HEVC, "hevc" }, { AV_CODEC_ID_VP8, "vp8" },
        { AV_CODEC_ID_VP9, "vp9" }, { AV_CODEC_ID_MPEG2VIDEO, "mpeg2" }, { AV_CODEC_ID_MPEG4, "mpeg4" },
        { AV_CODEC_ID_H263, "h263" }, { AV_CODEC_ID_AV1, "av1" } };
    printf("probe:");
    for (size_t i = 0; i < sizeof(ids) / sizeof(ids[0]); i++) printf(" %s=%d", ids[i].n, ffmpeg_vaapi_can_decode(ids[i].id));
    printf("\n");
    for (int a = 3; a < argc; a++) {
        static Pics h, s; double fh, mh, fs, ms;
        int nv = decode(argv[a], 1, &h, &fh, &mh);
        int r = decode(argv[a], 0, &s, &fs, &ms);
        if (nv < 0 || r < 0) { printf("%s: decode failed (%d, %d)\n", argv[a], nv, r); continue; }
        int n = h.n < s.n ? h.n : s.n, ys = (h.w + 63) & ~63, cs = ((h.w / 2) + 31) & ~31, maxd = 0; double worst = 99;
        for (int i = 0; i < n; i++) {
            double se = 0; long cnt = 0;
            for (int pl = 0; pl < 3; pl++) { int pw = pl ? h.w / 2 : h.w, ph = pl ? h.h / 2 : h.h, st = pl ? cs : ys;
                for (int r = 0; r < ph; r++) for (int x = 0; x < pw; x++) {
                    int d = h.p[i][pl][r * st + x] - s.p[i][pl][r * st + x]; se += d * d; if (abs(d) > maxd) maxd = abs(d); }
                cnt += (long)pw * ph; }
            double ps = se == 0 ? 99 : 10 * log10(255.0 * 255.0 * cnt / se); if (ps < worst) worst = ps;
        }
        printf("%s %dx%d: GPU frames %d of %d, %.0f fps, %.2f ms cpu/frame | software %.0f fps, %.2f ms | worst PSNR %.1f, max diff %d\n",
               argv[a], h.w, h.h, nv, h.total, fh, mh, fs, ms, worst, maxd);
        for (int i = 0; i < MAXF; i++) for (int pl = 0; pl < 3; pl++) { free(h.p[i][pl]); free(s.p[i][pl]); h.p[i][pl] = s.p[i][pl] = NULL; }
    }
    return 0;
}
