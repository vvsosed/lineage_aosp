// ffmpeg_vaapi_probe of the service (the tree's ffmpeg_vaapi.c with a test hook in the child),
// under the service's seccomp filter set as android::SetUpMinijail sets it.
//   probetest BASE_POLICY EXT_POLICY     PROBE_TEST=crash|hang in the environment for those cases
#include <libminijail.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "ffmpeg_vaapi.h"
#include "jail.inc"
int main(int argc, char** argv) {
    jail(argv[1], argv[2]);
    struct timespec a, b; clock_gettime(CLOCK_MONOTONIC, &a);
    ffmpeg_vaapi_probe();
    clock_gettime(CLOCK_MONOTONIC, &b);
    static const enum AVCodecID ids[] = { AV_CODEC_ID_H264, AV_CODEC_ID_HEVC, AV_CODEC_ID_VP8,
        AV_CODEC_ID_VP9, AV_CODEC_ID_MPEG2VIDEO, AV_CODEC_ID_MPEG4, AV_CODEC_ID_H263, AV_CODEC_ID_AV1 };
    printf("probe took %.0f ms:", (b.tv_sec - a.tv_sec) * 1e3 + (b.tv_nsec - a.tv_nsec) / 1e6);
    for (size_t i = 0; i < sizeof(ids) / sizeof(ids[0]); i++)
        printf(" %s=%d", avcodec_get_name(ids[i]), ffmpeg_vaapi_can_decode(ids[i]));
    printf("\nstill alive, pid %d\n", getpid());
    return 0;
}
