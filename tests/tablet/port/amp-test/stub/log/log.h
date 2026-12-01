#pragma once
#include <stdio.h>
#define ALOGE(...) (fprintf(stderr, "E " __VA_ARGS__), fputc('\n', stderr))
#define ALOGW(...) (fprintf(stderr, "W " __VA_ARGS__), fputc('\n', stderr))
#define ALOGI(...) (fprintf(stderr, "I " __VA_ARGS__), fputc('\n', stderr))
#define ALOGV(...) ((void)0)
