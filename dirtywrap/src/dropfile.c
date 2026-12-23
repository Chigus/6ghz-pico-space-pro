// SPDX-License-Identifier: GPL-2.0-only
// dropfile.c — evict a file's clean page-cache pages with POSIX_FADV_DONTNEED.
// Needs only a read-only fd, so it works on read-only system files as unprivileged
// shell. Dirty pages are never dropped, which makes "md5 returns to the on-disk
// value after this" a proof that the page was clean.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    for (int i = 1; i < argc; i++) {
        int fd = open(argv[i], O_RDONLY);
        if (fd < 0) {
            fprintf(stderr, "[-] open %s: %s\n", argv[i], strerror(errno));
            continue;
        }
        int r = posix_fadvise(fd, 0, 0, POSIX_FADV_DONTNEED);
        printf("%s: fadvise(DONTNEED) -> %d\n", argv[i], r);
        close(fd);
    }
    return 0;
}
