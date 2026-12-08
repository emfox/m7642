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
# The kernel base commit and the patch count come from META, so there is exactly one place
# that records what this baseline is built from.
BASE_COMMIT=$(sed -n 's/^kernel_base: *\([0-9a-f]\{7,\}\).*/\1/p' "$HERE"/META)
[ -n "$BASE_COMMIT" ] || { echo "ABORT: META has no kernel_base"; exit 1; }
PATCHES=$(ls "$HERE"/kernel/patches/*.patch | wc -l)
echo "reproducing $BASE_COMMIT + $PATCHES patches"
git -C $SRC checkout "$BASE_COMMIT"
git -C $SRC am --3way "$HERE"/kernel/patches/*.patch
test -z "$(git -C $SRC status --porcelain)" || { echo "ABORT: dirty tree"; exit 1; }

cp "$HERE"/kernel/config.raw $SRC/.config
# The initramfs must come from THIS archive, never from a machine-local directory.
$SRC/scripts/config --file $SRC/.config --set-str INITRAMFS_SOURCE "$HERE/initramfs"
INIRD=$HERE/initramfs

# The initramfs's /init must be BUILT here, not taken from the archive.  Until 2026-12-04 the
# archived init.c did not compile (a stray brace closed main() early and one mount was rw while
# its comment said read-only), so the archive carried a prebuilt binary and this script silently
# used it -- "reproducible" only in the pin-a-binary sense.  Both defects are fixed and a
# source-built init has been verified to boot (control run initctl, 2026-12-04 19:4x: Debian up,
# eth0 up).  Deleting the prebuilt copy makes that verification impossible to skip.
if [ -f "$INIRD/init.c" ]; then
	rm -f "$INIRD/init"
	${CC}gcc -static -O2 -o "$INIRD/init" "$INIRD/init.c" \
		|| { echo "ABORT: initramfs/init.c did not compile -- this baseline is not reproducible"; exit 1; }
	[ "$INIRD/init" -nt "$INIRD/init.c" ] || { echo "ABORT: init was not rebuilt"; exit 1; }
	echo "init: built from init.c ($(stat -c%s "$INIRD/init") bytes, md5 $(md5sum "$INIRD/init" | cut -c1-12))"
fi

make -C $SRC O=$OUT/build ARCH=arm64 CROSS_COMPILE=$CC olddefconfig
make -C $SRC O=$OUT/build ARCH=arm64 CROSS_COMPILE=$CC dtbs
# Modules must be built and copied into the initramfs BEFORE the Image link:
# the initramfs is embedded during that link, so a later copy only reaches the next build.
if grep -qx 'CONFIG_MODULES=y' "$HERE"/kernel/config.used; then
    make -C $SRC O=$OUT/build ARCH=arm64 CROSS_COMPILE=$CC -j"$(nproc)" modules
    # git does not track empty directories, and the release string comes from the
    # kernel itself, so create the staging dir rather than relying on the archive.
    KREL=$(cat $OUT/build/include/config/kernel.release 2>/dev/null || echo 7.3.5+)
    MDIR="$INIRD/lib/modules/$KREL"
    mkdir -p "$MDIR"
    find $OUT/build -name '*.ko' -exec cp -f {} "$MDIR"/ \;
fi
# git cannot store empty directories, and the initramfs needs /dev /proc /sys /run /tmp to exist
# before anything can be mounted -- without them /init fails at its very first mount and the box
# looks hung (measured 2026-12-04: 48 vs 44 cpio entries, and the 44-entry build never booted).
for d in dev proc run sys tmp; do mkdir -p "$INIRD/$d"; done

# make does NOT notice when the initramfs content changes: initramfs_data.o stays stale and
# the old archive is embedded (measured 2026-12-04: md5 unchanged after adding 19 .ko files).
rm -f $OUT/build/usr/initramfs_data.o $OUT/build/usr/initramfs_data.cpio \
      $OUT/build/usr/.initramfs_data.cpio.cmd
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
