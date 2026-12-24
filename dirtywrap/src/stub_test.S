// SPDX-License-Identifier: GPL-2.0-only
// stub_test.S — benign proof payload for aarch64: write("PWNED\n") then exit(0).
// Position independent; only pc-relative addressing, so it runs at any entry offset.
    .text
    .globl _start
_start:
    bti     c
    mov     x0, #1                  // fd = stdout
    adr     x1, msg
    mov     x2, #6                  // len
    mov     x8, #64                 // __NR_write
    svc     #0
    mov     x0, #0
    mov     x8, #93                 // __NR_exit
    svc     #0
msg:
    .ascii  "PWNED\n"
