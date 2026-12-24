// SPDX-License-Identifier: GPL-2.0-only
// directread.c — read a file's bytes with O_DIRECT (bypasses the page cache) and
// write them to stdout, so the on-disk content can be compared with the cached view.
// usage: directread <file> <offset> <length>    (offset/length must be 4096-aligned)
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    if (argc != 4) {
        fprintf(stderr, "usage: directread <file> <offset> <length>\n");
        return 2;
    }
    const char *path = argv[1];
    long off = strtol(argv[2], NULL, 0), len = strtol(argv[3], NULL, 0);
    int fd = open(path, O_RDONLY | O_DIRECT | O_CLOEXEC);
    if (fd < 0) {
        fprintf(stderr, "[-] open O_DIRECT %s: %s\n", path, strerror(errno));
        return 1;
    }
    char *buf;
    if (posix_memalign((void **)&buf, 4096, (size_t)len)) {
        fprintf(stderr, "[-] memalign\n");
        return 1;
    }
    ssize_t r = pread(fd, buf, (size_t)len, (off_t)off);
    if (r < 0) {
        fprintf(stderr, "[-] pread O_DIRECT: %s\n", strerror(errno));
        return 1;
    }
    fwrite(buf, 1, (size_t)r, stdout);
    fprintf(stderr, "[direct] %s off=%ld read %zd bytes\n", path, off, r);
    free(buf);
    close(fd);
    return 0;
}
