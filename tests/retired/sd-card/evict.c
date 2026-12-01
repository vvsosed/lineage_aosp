/* Drop the cached copy of the given files, so that the next read comes from the disk.
   Only clean pages that no process has mapped are dropped; data still waiting to be
   written is written first. */
#define _GNU_SOURCE
#include <fcntl.h>
#include <stdio.h>
#include <unistd.h>
int main(int argc, char **argv)
{
    int rc = 0;
    for (int i = 1; i < argc; i++) {
        int fd = open(argv[i], O_RDONLY);
        if (fd < 0) { perror(argv[i]); rc = 1; continue; }
        fdatasync(fd);
        if (posix_fadvise(fd, 0, 0, POSIX_FADV_DONTNEED)) rc = 1;
        close(fd);
    }
    return rc;
}
