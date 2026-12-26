#!/usr/bin/env bash
# Builds what Kindles with Linux before 3.2 need: a patched copy of the bundled
# loader and the touchscreen shim.
#   build/old-kernel/build.sh <ld-linux-armhf.so.3> <out dir> [chromium src]
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
LD_IN=$1 OUT=$2 SRC=${3:-}
LLVM=${SRC:+$SRC/third_party/llvm-build/Release+Asserts/bin/}
CLANG=${LLVM}clang
[ -n "$LLVM" ] && [ -x "$CLANG" ] || CLANG=clang
mkdir -p "$OUT"
python3 "$HERE/patch_ld.py" "$LD_IN" "$OUT/ld-linux-old-kernel.so.3"
"$CLANG" --target=armv7-linux-gnueabihf -mfpu=neon -mfloat-abi=hard -mthumb -O2 -fPIC \
    -fvisibility=hidden -fno-stack-protector -nostdlib -fuse-ld=lld -shared \
    -Wl,-soname,touchfix.so -Wl,-s -o "$OUT/touchfix.so" "$HERE/touchfix.c"
chmod 755 "$OUT/ld-linux-old-kernel.so.3" "$OUT/touchfix.so"
