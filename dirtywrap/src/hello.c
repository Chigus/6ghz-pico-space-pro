// SPDX-License-Identifier: GPL-2.0-only
// hello.c — inert test target for the page-cache overwrite primitive.
#include <unistd.h>
int main(void)
{
    write(1, "hello\n", 6);
    return 0;
}
