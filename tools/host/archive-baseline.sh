#!/bin/bash
# archive-baseline.sh <tag> -- freeze everything needed to rebuild an image bit-for-bit.
#
# Lessons: a baseline that is only an .img + a .config is not a baseline.  The initramfs
# (including the compiled /init), the kernel commit and the build scripts all change the
# produced image.  This copies all of them into baselines/<tag>/ and writes a MANIFEST that
# records the acceptance criteria of the image (tramp_at / kimage md5).
set -u
TAG=${1:?usage: archive-baseline.sh <tag>}
ROOT=$HOME/coding/m7642
BUILD=$HOME/coding/m7642-build
OUT=$BUILD/out
DST=$BUILD/baselines/$TAG
K=$BUILD/kernel/linux-735-net
G=$BUILD/kernel/linux-git
mkdir -p "$DST"

[ -f "$OUT/m7642-$TAG.img" ] || { echo "no such image: $OUT/m7642-$TAG.img" >&2; exit 1; }

cp -a "$OUT/m7642-$TAG.img"  "$DST/image.img"
cp -a "$OUT/m7642-$TAG.meta" "$DST/image.meta"
cp -a "$K/.config"           "$DST/kernel.config"
tar -C "$HOME/coding/m7642-build" -czf "$DST/initramfs-mt76.tar.gz" initramfs-mt76
{ git -C "$G" rev-parse HEAD; git -C "$G" branch --show-current; } > "$DST/kernel.git"
git -C "$G" diff --stat > "$DST/kernel.worktree.diffstat"
md5sum "$ROOT"/tools/host/*.sh > "$DST/scripts.md5" 2>/dev/null

{
  echo "# baseline: $TAG"
  echo
  echo "created : $(date -Iseconds)"
  echo "image   : $(md5sum "$DST/image.img" | cut -d' ' -f1)"
  echo "config  : $(md5sum "$DST/kernel.config" | cut -d' ' -f1)"
  echo "kernel  : $(head -1 "$DST/kernel.git")  branch=$(tail -1 "$DST/kernel.git")"
  echo "init    : $(md5sum "$BUILD/initramfs-mt76/init" 2>/dev/null | cut -d' ' -f1) ($(stat -c%s "$BUILD/initramfs-mt76/init" 2>/dev/null) bytes)"
  echo
  echo "## acceptance criteria (must match image.meta)"
  grep -E "tramp_at|kimage|align|nop" "$DST/image.meta" | sed 's/^/    /'
  echo
  echo "## rebuild"
  echo '    cp baselines/'"$TAG"'/kernel.config $K/.config'
  echo '    rm -rf $BUILD/initramfs-mt76 && tar -C $BUILD -xzf baselines/'"$TAG"'/initramfs-mt76.tar.gz'
  echo '    tools/host/build-image.sh linux-735-net <newtag>'
  echo '    # then compare .meta tramp_at/kimage with the values above'
} > "$DST/MANIFEST.md"

echo "archived to $DST"
ls -la "$DST" | awk 'NR>1{print "  "$5" "$9}'
