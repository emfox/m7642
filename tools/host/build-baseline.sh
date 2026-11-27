#!/bin/bash
# build-baseline.sh <bl1|bl2> [--check]
#
# Rebuild one of the archived baselines from its recorded triple
#   (git tag, config file, expected image md5)
# and verify the result.  --check only verifies the tag/config side (no build).
#
# Why this exists: the two baselines share the *same kernel code*.  What makes
# bl2 different from bl1 is six Kconfig symbols in .config (USB_SUPPORT, USB,
# USB_EHCI_HCD, USB_EHCI_ROOT_HUB_TT, MP_USB_MSTAR, USB_ANNOUNCE_NEW_DEVICES),
# and .config lives in the out-of-tree build dir -- not in git.  So a baseline is
# the *pair* (code tag + config file); this script is the single place that knows
# which pair is which, and it refuses to run if the pieces do not match.
set -u
ROOT=$HOME/coding/m7642
KROOT=$HOME/coding/m7642-build/kernel
SRC=$KROOT/linux-git
K=$KROOT/linux-735-base
OUT=$HOME/coding/m7642-build/out
export PATH=$HOME/coding/m7642-build/toolchain/gcc13/bin:$PATH
# Keep the kernel version string stable (cosmetic).  NOTE: the image md5 is
# still NOT a stable identity -- the initramfs cpio carries file mtimes, so two
# builds of the same baseline differ.  A baseline's identity is (code tag,
# config md5); its reproducibility is proven by *running* it, not by hashing.
export KBUILD_BUILD_TIMESTAMP="2026-11-26 12:00:00 CST"
export KBUILD_BUILD_USER=baseline KBUILD_BUILD_HOST=m7642

BL=${1:?usage: build-baseline.sh <bl1|bl2> [--check]}
MODE=${2:-}

case "$BL" in
bl1) TAG=m7642-bl1; IMG_MD5=618c4cda4059841b2d7d122f38001193; CODE=254c5bbd8
     CFG=$ROOT/probes/configs/m7642-bl1.config; CFG_MD5=b35b32680cc08e202b8cb457ae9678a0
     WHAT="bare 7.3.5 + dmesg channel (no USB stack at all)" ;;
bl2) TAG=m7642-bl2; IMG_MD5=5c6bf281357e1500c53da400ea83ba3d; CODE=254c5bbd8
     CFG=$ROOT/probes/configs/m7642-bl2.config; CFG_MD5=1aaf0f59a39e85b9acd5aaa78de725fa
     WHAT="vendor MStar EHCI stack, MT7663 enumerates" ;;
emmc1) TAG=m7642-emmc1; IMG_MD5=1069b170a784cc6543eceb6b94f75a64
     CFG=$ROOT/probes/configs/m7642-735-emmc.config; CFG_MD5=9c5325f8ea48e9aa7634d5d94ac9c1ab
     CODE=1c777fb35
     WHAT="eMMC read+write complete: MStar/mboot partition parser (26 partitions), 4 KiB write + fsync + read-back verified on the medium" ;;
*)   echo "unknown baseline '$BL' (bl1|bl2|emmc1)"; exit 1 ;;
esac

echo "== $BL: $WHAT"
echo "   code tag   : $TAG"
echo "   config     : $CFG"

# 1) code: the tag must point at the recorded commit
want_code=${WANT_CODE:-$CODE}
have_code=$(git -C "$SRC" rev-parse --short "$TAG" 2>/dev/null) || {
	echo "ABORT: tag $TAG missing in $SRC"; exit 2; }
[ "$have_code" = "$want_code" ] || {
	echo "ABORT: tag $TAG is $have_code, expected $want_code"; exit 2; }
cur=$(git -C "$SRC" rev-parse --short HEAD)
echo "   tag commit : $have_code (HEAD is $cur)"

# 2) config: the archived file must be the *normalised* one (md5 matches build)
[ -f "$CFG" ] || { echo "ABORT: no $CFG"; exit 2; }
got=$(md5sum "$CFG" | cut -d' ' -f1)
[ "$got" = "$CFG_MD5" ] || { echo "ABORT: config md5 $got != $CFG_MD5"; exit 2; }
echo "   config md5 : $got (normalised) ok"

[ "$MODE" = "--check" ] && { echo "== check only, nothing built"; exit 0; }

# 3) build from exactly that config
cp "$CFG" "$K/.config"
make -C "$SRC" O="$K" ARCH=arm64 CROSS_COMPILE=aarch64-buildroot-linux-gnu- olddefconfig >/dev/null 2>&1 || {
	echo "ABORT: olddefconfig failed"; exit 3; }
after=$(md5sum "$K/.config" | cut -d' ' -f1)
[ "$after" = "$CFG_MD5" ] || {
	echo "ABORT: olddefconfig changed the config ($after != $CFG_MD5) - archive is not normalised"; exit 3; }

"$ROOT/tools/host/build-image.sh" linux-735-base "$BL" || { echo "ABORT: build failed"; exit 4; }
got_img=$(md5sum "$OUT/m7642-$BL.img" | cut -d' ' -f1)
echo "== image md5 $got_img (archived artifact was $IMG_MD5)"
echo "   A different md5 is expected between builds (initramfs mtimes); what must"
echo "   hold is the behaviour.  Verify with:  tools/host/run-image.sh $BL"
echo "== next: tools/host/run-image.sh $BL    (expect the verdict in BASELINES.md)"
