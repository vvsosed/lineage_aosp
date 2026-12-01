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
