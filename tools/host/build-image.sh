#!/bin/bash
# build-image.sh <out-tree> <tag>
#
# Build a kernel in an out-of-tree build dir and wrap it into a bootable
# m7642-<tag>.img with the hand-over trampoline, so that
#   /init -> dmesg to PA 0x23082000 -> SysRq crash -> panic entry intercepted
#   -> hand over to the factory kernel -> Android boots -> run-image.sh reads it
#
# Baseline verified 2026-11-26 11:47: tree linux-735-base, Image aae3128a,
# image base0 c5ecaa0f, 11971 bytes of dmesg read back, verdict RAN.
#
# The panic entry is resolved from System.map on every build (it moves with the
# code); the word at that offset must be a function prologue.  Cost of getting
# this wrong: the patch either does nothing or corrupts code, and every run then
# looks like "the kernel hangs" - i.e. a false negative.
set -euo pipefail
TREE=${1:?usage: build-image.sh <out-tree> <tag>   (e.g. linux-735-base base0)}
TAG=${2:?usage: build-image.sh <out-tree> <tag>}
ROOT=$HOME/coding/m7642
KROOT=$HOME/coding/m7642-build/kernel
K=$KROOT/$TREE
SRC=$KROOT/linux-git
OUT=$HOME/coding/m7642-build/out
export PATH=$HOME/coding/m7642-build/toolchain/gcc13/bin:$PATH
KI_VADDR=0xffffffc080000000

[ -f "$K/.config" ] || { echo "no .config in $K"; exit 1; }

# Baseline-critical symbols.  These were silently OFF in linux-735-ir/.config on
# 2026-11-26 and would have produced a kernel whose /init cannot write the report
# page at all -> another round of "it hangs".
for s in CONFIG_DEVMEM=y CONFIG_MAGIC_SYSRQ=y CONFIG_DEVTMPFS=y; do
	grep -qx "$s" "$K/.config" || { echo "ABORT: $s missing from $K/.config"; exit 1; }
done
grep -qx "# CONFIG_STRICT_DEVMEM is not set" "$K/.config" || { echo "ABORT: STRICT_DEVMEM is on"; exit 1; }
grep -q '^CONFIG_INITRAMFS_SOURCE="' "$K/.config" || { echo "ABORT: no built-in initramfs"; exit 1; }

echo "== [1/4] dtbs   (must be a separate make: the built-in DTB is .incbin'ed"
echo "          via arch/arm64/kernel/m7642-dtb.o, and a combined make races)"
# The .incbin'ed DTB only picks up a new .dtb when this object is rebuilt, and
# make does not notice the dependency - so delete it unconditionally.  Cost of
# forgetting: a DTS change silently does nothing and the run "proves" the old
# device tree (i.e. another false negative).
rm -f "$K/arch/arm64/kernel/m7642-dtb.o"
rm -f "$K"/arch/arm64/boot/dts/mstar/*.dtb
make -C "$SRC" O="$K" ARCH=arm64 CROSS_COMPILE=aarch64-buildroot-linux-gnu- \
	-j"$(nproc)" dtbs 2>&1 | tail -5 || { echo "ABORT: dtbs failed (a stale .dtb would be embedded silently)"; exit 1; }

# Modules have to be built and copied BEFORE the vmlinux link: the initramfs is embedded during
# that link, so a copy made afterwards only reaches the *next* image (measured
# 2026-12-01: two builds in a row ran the previous module build, which silently
# undid a driver change).  Cost of forgetting
# (2026-11-30): a driver change was built, an image was flashed, the box booted
# the old module, and the run "proved" the change had no effect.
INIRD=$(sed -n 's/^CONFIG_INITRAMFS_SOURCE="\(.*\)"/\1/p' "$K/.config")
# A baseline archive is read-only: this script copies modules into the initramfs, so
# pointing INITRAMFS_SOURCE at baseline/ would silently dirty the reference (it happened
# on 2026-12-04: nine .ko files landed in baseline/exact1).  Daily work must go through
# tools/host/ws.sh, which builds in ~/coding/m7642-work/<ws>/.
case "$INIRD" in
	*/baseline/*) echo "ABORT: INITRAMFS_SOURCE points into a baseline archive: $INIRD"; exit 1 ;;
esac

if [ -n "$INIRD" ] && [ -d "$INIRD" ] && grep -qx 'CONFIG_MODULES=y' "$K/.config"; then
	echo "== [2/3] modules -> $INIRD/lib/modules"
	make -C "$SRC" O="$K" ARCH=arm64 CROSS_COMPILE=aarch64-buildroot-linux-gnu- \
		-j"$(nproc)" modules 2>&1 | tail -3
	MDIR=$(ls -d "$INIRD"/lib/modules/* 2>/dev/null | head -1)
	[ -n "$MDIR" ] || { echo "ABORT: no lib/modules dir in $INIRD"; exit 1; }
	n=0
	while IFS= read -r ko; do
		cp -f "$ko" "$MDIR/" && n=$((n + 1))
	done < <(find "$K" -name '*.ko')
	echo "   $n modules copied (were stale snapshots before)"
fi

echo "== [3/4] vmlinux Image"
make -C "$SRC" O="$K" ARCH=arm64 CROSS_COMPILE=aarch64-buildroot-linux-gnu- \
	-j"$(nproc)" vmlinux Image 2>&1 | tail -3

IMG=$K/arch/arm64/boot/Image
python3 - "$IMG" <<'PY'
import sys
d=open(sys.argv[1],'rb').read(4)
assert d[:2]==b'MZ', "Image is not a bare arm64 Image (container-in-container?)"
print("   Image %d bytes, bare arm64 ok" % __import__('os').path.getsize(sys.argv[1]))
PY

echo "== [4/4] hand-over container"
PANIC=$(awk '$3=="panic"{print $1}' "$K/System.map" | head -1)
[ -n "$PANIC" ] || { echo "ABORT: no panic symbol"; exit 1; }
POFF=$(python3 -c "print(hex(int('$PANIC',16) - $KI_VADDR))")
WORD=$(python3 -c "import struct;print(hex(struct.unpack_from('<I',open('$IMG','rb').read(),$POFF)[0]))")
echo "   panic=$PANIC off=$POFF word=$WORD"
case "$WORD" in
	0x??bf???|0xa9*) ;;	# stp x29,x30,[sp,#-N]!  / stp ... prologue
	*) echo "   NOTE: word is not a classic stp prologue - check it before trusting a HUNG verdict" ;;
esac

cd "$ROOT/probes/handoff"
KERNEL=$K PANIC_DUMP_VA=0 ./mk-multi.sh "$TAG" d0=save "$POFF=restore" 2>&1 | tail -8
echo "== done: $OUT/m7642-$TAG.img"
md5sum "$OUT/m7642-$TAG.img"
echo "== next: tools/host/run-image.sh $TAG"
