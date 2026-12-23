#!/usr/bin/env python3
"""Copy one section's raw bytes out of an ELF (stand-in for objcopy -O binary).

usage: python -I extract_section.py <elf> <section> <out.bin>
Requires pyelftools (pip install pyelftools).
"""
# SPDX-License-Identifier: GPL-2.0-only
import sys
from elftools.elf.elffile import ELFFile


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    elf_path, sec_name, out_path = sys.argv[1:4]
    with open(elf_path, "rb") as f:
        sec = ELFFile(f).get_section_by_name(sec_name)
        if sec is None:
            sys.exit(f"no section {sec_name}")
        data = sec.data()
    with open(out_path, "wb") as f:
        f.write(data)
    print(f"{sec_name}: {len(data)} bytes -> {out_path}")


if __name__ == "__main__":
    main()
