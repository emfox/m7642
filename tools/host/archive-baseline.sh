#!/bin/bash
# archive-baseline.sh <tag> -- freeze everything needed to rebuild an image bit-for-bit.
#
# Lessons: a baseline that is only an .img + a .config is not a baseline.  The initramfs
# (including the compiled /init), the kernel commit and the build scripts all change the
# produced image.  This copies all of them into baselines/<tag>/ and writes a MANIFEST that
# records the acceptance criteria of the image (tramp_at / kimage md5).
set -u
TAG=${1:?usage: archive-baseline.sh <tag> [boots|broken|unverified]}
STATUS=${2:-unverified}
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
{ git -C "$G" rev-parse HEAD
  b=$(git -C "$G" branch --show-current); [ -n "$b" ] || b="(detached)"; echo "$b"
  git -C "$G" status --short | head -20; } > "$DST/kernel.git"
git -C "$G" diff --stat > "$DST/kernel.worktree.diffstat"
md5sum "$ROOT"/tools/host/*.sh "$ROOT"/probes/handoff/* > "$DST/scripts.md5" 2>/dev/null
{ "$HOME/coding/m7642-build/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-gcc" --version | head -1
  echo "PATH=$HOME/coding/m7642-build/toolchain/gcc13/bin"; } > "$DST/toolchain.txt"
{ echo "# board prerequisites for /init to switch_root (checked from Android):"
  echo "    /data/local/root/.m7642-switch-root   (marker)"
  echo "    /data/local/root/sbin/init.m7642      (executable)"
  echo "    /data/local/root/bin/sh               (exists)"
  echo "# without these /init dumps and resets instead of booting Debian"; } > "$DST/board-prereq.md"

{
  echo "# baseline: $TAG"
  echo
  echo "**boot status: $STATUS**"
  [ "$STATUS" = boots ] || echo
  [ "$STATUS" = boots ] || echo "> This directory is NOT a verified-good baseline (status: $STATUS)."
  echo
  echo "created : $(date -Iseconds)"
  echo "image   : $(md5sum "$DST/image.img" | cut -d' ' -f1)"
  echo "config  : $(md5sum "$DST/kernel.config" | cut -d' ' -f1)"
  echo "kernel  : $(head -1 "$DST/kernel.git")  branch=$(tail -1 "$DST/kernel.git")"
  echo "init    : $(tar -xzOf "$DST/initramfs-mt76.tar.gz" initramfs-mt76/init 2>/dev/null | md5sum | cut -d' ' -f1) ($(tar -xzOf "$DST/initramfs-mt76.tar.gz" initramfs-mt76/init 2>/dev/null | wc -c) bytes, from tarball)"
  echo
  echo "## acceptance criteria (must match image.meta)"
  grep -E "tramp_at|kimage|align|nop" "$DST/image.meta" | sed 's/^/    /'
  echo
  echo "## rebuild and verify (copy-paste as-is)"
  echo '    B=$HOME/coding/m7642-build; T=rebuild-'"$TAG"'; C='$(head -1 "$DST/kernel.git")''
  echo '    tar -C $B -xzf $B/baselines/'"$TAG"'/initramfs-mt76.tar.gz'
  echo '    cp $B/baselines/'"$TAG"'/kernel.config $B/kernel/linux-735-net/.config'
  echo '    git -C $B/kernel/linux-git checkout -q $C'
  echo '    (cd $HOME/coding/m7642 && tools/host/build-image.sh linux-735-net $T)'
  echo '    diff <(grep -E "tramp_at|kimage|align|nop" $B/baselines/'"$TAG"'/image.meta) \'
  echo '         <(grep -E "tramp_at|kimage|align|nop" $B/out/m7642-$T.meta) && echo FINGERPRINT MATCH'
  echo
  echo "## what is NOT recorded here"
  echo "- the board-side /data/local/root contents (see board-prereq.md for what must exist)"
  echo "- the TV's power/BCB state; install via tools/host/boot-file.sh"
} > "$DST/MANIFEST.md"

echo "archived to $DST"
ls -la "$DST" | awk 'NR>1{print "  "$5" "$9}'
