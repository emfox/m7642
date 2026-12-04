#!/bin/sh
# 从 git 里的原始资料复现 exact1。不依赖任何不可重建的二进制。
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-/tmp/m7642-repro-exact1}
SRC=$OUT/linux
CC=aarch64-buildroot-linux-gnu-
export PATH=${TOOLCHAIN:-/home/emfox/coding/m7642-build/toolchain/gcc13/bin}:$PATH

mkdir -p $OUT
[ -d $SRC/.git ] || git clone --filter=blob:none --no-checkout \
    https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git $SRC
git -C $SRC checkout 988117cc1
git -C $SRC am --3way "$HERE"/kernel/patches/*.patch
test -z "$(git -C $SRC status --porcelain)" || { echo "ABORT: dirty tree"; exit 1; }

cp "$HERE"/kernel/config.raw $SRC/.config
make -C $SRC O=$OUT/build ARCH=arm64 CROSS_COMPILE=$CC olddefconfig
make -C $SRC O=$OUT/build ARCH=arm64 CROSS_COMPILE=$CC dtbs
make -C $SRC O=$OUT/build ARCH=arm64 CROSS_COMPILE=$CC -j"$(nproc)" Image

echo "== Image 指纹 =="
python3 - "$OUT/build/arch/arm64/boot/Image" <<'PY'
import struct,sys
d=open(sys.argv[1],'rb').read()
print("  image_size = %#x" % struct.unpack_from('<Q',d,16)[0])
PY
echo "== 期望 =="
grep -E "image_size|tramp_at|kimage_md5" "$HERE"/fingerprints.txt
echo "== 下一步：tools/host/build-image.sh <tag>，然后 tools/host/baseline-check.sh =="
