#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# build.sh — 重新编译 device/ 下的 arm64 程序。只在修改了本目录的 .c/.S 源码后需要；
# 日常使用不需要编译，直接双击上层的 6GHz-apply.bat 即可。
#
# 前置条件（任选其一提供 zig）：
#   · pip install ziglang pyelftools        （zig 通过 `python -m ziglang` 调用）
#   · 把 zig.exe 所在目录加入 PATH，并 pip install pyelftools
#   · ZIG=/path/to/zig bash build.sh
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
PKG="$(cd "$SRC/.." && pwd)"
CACHE="${TMPDIR:-/tmp}/6ghz-zig-cache"
mkdir -p "$CACHE"
export ZIG_GLOBAL_CACHE_DIR="$CACHE" ZIG_LOCAL_CACHE_DIR="$CACHE"

if [ -n "${ZIG:-}" ]; then
    ZIGC=("$ZIG")
elif command -v zig >/dev/null 2>&1; then
    ZIGC=(zig)
elif python -c "import ziglang" >/dev/null 2>&1; then
    ZIGC=(python -m ziglang)
else
    echo "找不到 zig：pip install ziglang pyelftools，或用 ZIG=<路径> 指定" >&2
    exit 1
fi
python -c "import elftools" >/dev/null 2>&1 || { echo "缺少 pyelftools：pip install pyelftools" >&2; exit 1; }
case "${ZIGC[0]}" in
    python|python3) ;;
    *) ZIGC[0]="$(cygpath -m "${ZIGC[0]}" 2>/dev/null || echo "${ZIGC[0]}")" ;;
esac

src="$(cygpath -m "$SRC")"
out="$(cygpath -m "$PKG/device")"
CC=("${ZIGC[@]}" cc -target aarch64-linux-musl -static -O2)

"${CC[@]}" -o "$out/dw"         "$src/dw.c"
"${CC[@]}" -o "$out/dropfile"   "$src/dropfile.c"
"${CC[@]}" -o "$out/pcstat"     "$src/pcstat.c"
"${CC[@]}" -o "$out/directread" "$src/directread.c"

# The payload stub: NAME is the binary it is planted in (only used in log lines).
"${CC[@]}" -nostdlib -Wl,--build-id=none "-DNAME=\"cmd\"" -o "$CACHE/stub_cmd.elf" "$src/stub_wifi.S"
python "$src/extract_section.py" "$CACHE/stub_cmd.elf" .text "$out/stub_cmd.bin"
rm -f "$CACHE/stub_cmd.elf"

# The restore slice must be longer than the stub, otherwise the stub's tail stays behind.
stub_n=$(wc -c < "$PKG/device/stub_cmd.bin")
orig_n=$(wc -c < "$PKG/device/orig_cmd.bin")
if [ "$orig_n" -le "$stub_n" ]; then
    echo "警告：device/orig_cmd.bin（$orig_n 字节）不比 stub_cmd.bin（$stub_n 字节）长，" >&2
    echo "      请运行 python src/prep_target.py orig/system-cmd-<构建号>.bin 重新切一份" >&2
    exit 1
fi
echo "构建完成："
ls -la "$PKG/device"
