// SPDX-License-Identifier: GPL-2.0-only
// pcstat.c — report which pages of a file are resident in the page cache (mincore).
// usage: pcstat <file> [file...]   prints "resident/total pages" and the first
// resident page indices, so page-cache eviction can be observed directly.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    for (int i = 1; i < argc; i++) {
        int fd = open(argv[i], O_RDONLY);
        if (fd < 0) {
            fprintf(stderr, "[-] open %s: %s\n", argv[i], strerror(errno));
            continue;
        }
        struct stat st;
        if (fstat(fd, &st) < 0) {
            fprintf(stderr, "[-] fstat %s: %s\n", argv[i], strerror(errno));
            close(fd);
            continue;
        }
        size_t len = (size_t)st.st_size;
        void *p = mmap(NULL, len, PROT_NONE, MAP_PRIVATE, fd, 0);
        if (p == MAP_FAILED) {
            fprintf(stderr, "[-] mmap %s: %s\n", argv[i], strerror(errno));
            close(fd);
            continue;
        }
        size_t npg = (len + 4095) / 4096;
        unsigned char *vec = calloc(npg, 1);
        if (mincore(p, len, vec) < 0) {
            fprintf(stderr, "[-] mincore %s: %s\n", argv[i], strerror(errno));
            munmap(p, len);
            close(fd);
            continue;
        }
        size_t res = 0, shown = 0;
        printf("%s: ", argv[i]);
        for (size_t k = 0; k < npg; k++) {
            if (vec[k] & 1) {
                res++;
                if (shown < 12) {
                    printf("%s%zu", shown ? "," : "", k);
                    shown++;
                }
            }
        }
        printf("%s (%zu/%zu pages resident)\n", shown ? " ..." : "", res, npg);
        free(vec);
        munmap(p, len);
        close(fd);
    }
    return 0;
}
