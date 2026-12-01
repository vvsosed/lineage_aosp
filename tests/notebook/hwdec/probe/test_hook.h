// Test only: PROBE_TEST=crash makes the probe's child crash, PROBE_TEST=hang makes it hang.
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
static void test_hook(void) {
    const char* m = getenv("PROBE_TEST");
    if (m && !strcmp(m, "crash")) { volatile int* p = 0; *p = 1; }
    if (m && !strcmp(m, "hang")) for (;;) { struct timespec t = { 1, 0 }; nanosleep(&t, 0); }
}
