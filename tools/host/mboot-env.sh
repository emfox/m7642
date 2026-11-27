#!/bin/bash
# mboot-env.sh [--fix] -- read (and optionally repair) the mboot environment
#
# Why this exists: mboot loads a boot image according to the environment, not
# according to our assumptions:
#
#   bootcmd     mmc read.p 0x23000000 dtb  0x00100000; mmc read.p 0x25000000 boot     0x02000000; bootm 0x25000000
#   recoverycmd mmc read.p 0x23000000 dtb  0x00100000; mmc read.p 0x25000000 recovery 0x02000000; bootm 0x25000000
#
# (flash-and-recovery.md section 4).  Our container needs the *whole* 0x02000000
# read: the first ~21 MB of it is the factory kernel that carries our entry stub,
# and at 0x1400000 sits our own Image, which mboot loads as the "ramdisk" to
# 0x21280000.  If a rescue package leaves a shorter read behind, mboot loads a
# truncated image and the box stops at mboot's own logo with no adb.
#
# Layout (confirmed-facts.md section D): two 64 KiB copies of the environment live
# on mmcblk0 at 0x9e0000 (primary) and 0x9f0000 (backup), each with crc32 over
# bytes [4:0x10000] in its first four bytes.
#
# NOTE: the blocks are binary.  Read them with `adb exec-out` into a file;
# command substitution silently drops NUL bytes.
set -u
FIX=${1:-}
ROOT=$HOME/coding/m7642
ADB=$ROOT/tools/tv/adb/platform-tools/adb
TV=192.168.10.60:5555
TMP=$HOME/coding/m7642-build/logs/env-$(date +%H%M)
mkdir -p "$TMP"
SKIP_PRIMARY=2528      # 0x9e0000 / 4096
SKIP_BACKUP=2544       # 0x9f0000 / 4096

grab(){ # <skip> <out>
	local i
	for i in 1 2 3; do
		timeout 10 $ADB connect $TV >/dev/null 2>&1
		timeout 60 $ADB -s $TV exec-out \
			"su -c '/vendor/bin/busybox dd if=/dev/block/mmcblk0 bs=4096 skip=$1 count=16 2>/dev/null'" \
			> "$2" 2>/dev/null
		[ "$(stat -c %s "$2" 2>/dev/null || echo 0)" = "65536" ] && return 0
		sleep 1
	done
	return 1
}

echo "== reading the two 64 KiB environment copies"
grab $SKIP_PRIMARY "$TMP/env0.bin" || echo "   env0: read failed"
grab $SKIP_BACKUP  "$TMP/env1.bin" || echo "   env1: read failed"

for f in env0 env1; do
	[ "$(stat -c %s "$TMP/$f.bin" 2>/dev/null || echo 0)" = "65536" ] || continue
	echo "== $f"
	python3 "$ROOT/tools/host/envtool.py" list "$TMP/$f.bin" |
		grep -E "bootcmd|recoverycmd|WDT_ENABLE|MstarUpgrade_complete" || echo "   (keys not found)"
	python3 "$ROOT/tools/host/envtool.py" verify "$TMP/$f.bin" || true
done

if [ "$FIX" != "--fix" ]; then
	echo "== read only; pass --fix to repair recoverycmd/bootcmd (blocks in $TMP)"
	exit 0
fi

echo "== repairing both copies"
# WDT_ENABLE=1 is what a rescue package leaves behind here, and it makes mboot arm
# a short watchdog before the kernel runs: our kernels then die before /init can
# report anything, which looks exactly like "no dump, constant power".  The
# official packages set it to 0 (flash-and-recovery.md:489).
RC='mmc read.p 0x23000000 dtb 0x00100000; mmc read.p 0x25000000 recovery 0x02000000; bootm 0x25000000'
BC='mmc read.p 0x23000000 dtb 0x00100000; mmc read.p 0x25000000 boot 0x02000000; bootm 0x25000000'
for f in env0 env1; do
	[ "$(stat -c %s "$TMP/$f.bin" 2>/dev/null || echo 0)" = "65536" ] || { echo "   $f: no block, skipped"; continue; }
	python3 "$ROOT/tools/host/envtool.py" set "$TMP/$f.bin" \
		"recoverycmd=$RC" "bootcmd=$BC" "MstarUpgrade_complete=1" \
		"WDT_ENABLE=0" >/dev/null
	python3 "$ROOT/tools/host/envtool.py" verify "$TMP/$f.bin" || { echo "   $f: verify failed"; exit 1; }
	echo "   $f: rewritten"
done

for pair in "env0 $SKIP_PRIMARY" "env1 $SKIP_BACKUP"; do
	set -- $pair; f=$1; skip=$2
	[ -f "$TMP/$f.bin" ] || continue
	[ "$(stat -c %s "$TMP/$f.bin")" = "65536" ] || continue
	timeout 120 $ADB -s $TV push "$TMP/$f.bin" /data/local/tmp/$f.bin >/dev/null 2>&1
	timeout 60 $ADB -s $TV exec-out \
		"su -c '/vendor/bin/busybox dd if=/data/local/tmp/$f.bin of=/dev/block/mmcblk0 bs=4096 seek=$skip count=16 conv=notrunc'" \
		>/dev/null 2>&1
	timeout 30 $ADB -s $TV exec-out "su -c '/vendor/bin/busybox sync'" >/dev/null 2>&1
	echo "   $f: written back (skip=$skip)"
done

echo "== done; power-cycle the box, then rerun this script to confirm"
