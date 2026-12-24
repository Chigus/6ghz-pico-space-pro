#!/usr/bin/env python3
"""prep_target.py — 系统升级后重新准备还原用的原始字节。

用法: python -I prep_target.py <拉取下来的 /system/bin/cmd> [--out ../device/orig_cmd.bin] [--len 2048]

  1. 从 ELF 头算出入口点（e_entry）对应的文件偏移；
  2. 从该偏移切出 --len 字节，写成 orig_cmd.bin（还原时原样写回）；
  3. 打印整个文件的 md5 —— 需要填进 ../6ghz-apply.sh 的 ORIG= 和 BUILD_OK=。

拉取命令（在本目录的 platform-tools 下执行）：
    adb pull /system/bin/cmd cmd.bin
只用标准库。
"""
# SPDX-License-Identifier: GPL-2.0-only
import argparse
import hashlib
import struct
import sys
from pathlib import Path

PT_LOAD = 1


def entry_file_offset(data: bytes) -> int:
    if data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
        sys.exit("不是 64 位小端 ELF")
    e_entry, e_phoff = struct.unpack_from("<QQ", data, 24)
    e_phentsize, e_phnum = struct.unpack_from("<HH", data, 54)
    for i in range(e_phnum):
        p_type, p_flags, p_offset, p_vaddr = struct.unpack_from("<IIQQ", data, e_phoff + i * e_phentsize)
        p_filesz = struct.unpack_from("<Q", data, e_phoff + i * e_phentsize + 32)[0]
        if p_type == PT_LOAD and p_vaddr <= e_entry < p_vaddr + p_filesz:
            return e_entry - p_vaddr + p_offset
    sys.exit("入口点不在任何 PT_LOAD 段内")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("elf")
    ap.add_argument("--out", default=str(Path(__file__).resolve().parent.parent / "device" / "orig_cmd.bin"))
    ap.add_argument("--len", type=int, default=2048)
    a = ap.parse_args()
    data = Path(a.elf).read_bytes()
    off = entry_file_offset(data)
    chunk = data[off:off + a.len]
    if len(chunk) != a.len:
        sys.exit(f"文件太短：入口偏移 {off:#x} 之后不足 {a.len} 字节")
    Path(a.out).write_bytes(chunk)
    print(f"入口文件偏移: {off:#x}")
    print(f"已写出 {a.len} 字节 -> {a.out}")
    print(f"整文件 md5: {hashlib.md5(data).hexdigest()}")
    print("请把上面的 md5 填入 6ghz-apply.sh 的 ORIG=，并把构建号填入 BUILD_OK=")


if __name__ == "__main__":
    main()
