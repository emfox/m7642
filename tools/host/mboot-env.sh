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
# read: the first 21 MB of it is the factory kernel that carries our entry stub,
# and at 0x1400000 sits our own Image, which mboot loads as the "ramdisk" to
# 0x21280000.  If a rescue package leaves a shorter read behind (the older
# factory value read only 0x00800000 to 0x45000000), mboot loads a truncated
# image and the box stops at mboot's own logo with no adb -- which is exactly the
# state that has cost several U-disk rescues today.
#
# So: after any factory rescue flash, read this first.
#
# Layout (confirmed-facts.md section D): two byte-identical 64 KiB copies of the
# environment live on mmcblk0 at 0x9e0000 (primary) and 0x9f0000 (backup), each
# with crc32 over bytes [4:0x10000] in its first four bytes.
set -u
FIX=${1:-}
ROOT=$HOME/coding/m7642
TVSH=$ROOT/tools/host/tvsh.sh
ADB=$ROOT/tools/tv/adb/platform-tools/adb
TV=192.168.10.60:5555
TMP=$HOME/coding/m7642-build/logs/env-$(date +%H%M)
mkdir -p "$TMP"

SKIP_PRIMARY=2528      # 0x9e0000 / 4096
SKIP_BACKUP=2544       # 0x9f0000 / 4096

echo "== reading the two 64 KiB environment copies"
$TVSH "/vendor/bin/busybox dd if=/dev/block/mmcblk0 bs=4096 skip=$SKIP_PRIMARY count=16 2>/dev/null" > "$TMP/env0.hex"
$TVSH "/vendor/bin/busybox dd if=/dev/block/mmcblk0 bs=4096 skip=$SKIP_BACKUP count=16 2>/dev/null" > "$TMP/env1.hex"

for f in env0 env1; do
	python3 - "$TMP/$f.hex" "$TMP/$f.bin" <<'PY'
import re, sys
b = bytearray()
for line in open(sys.argv[1], errors="replace"):
	m = re.search(r"^\s*([0-9a-fA-F]{8,16}):((?:\s+[0-9a-fA-F]{2})+)", line)
	if m:
		b += bytes(int(t, 16) for t in m.group(2).split())
open(sys.argv[2], "wb").write(bytes(b))
PY
done

for f in env0 env1; do
	if [ "$(stat -c %s "$TMP/$f.bin" 2>/dev/null || echo 0)" != "65536" ]; then
		echo "   $f: not 64 KiB, skipping"; continue
	fi
	echo "== $f"
	python3 "$ROOT/tools/host/envtool.py" list "$TMP/$f.bin" | grep -E "bootcmd|recoverycmd|WDT_ENABLE|MstarUpgrade_complete|crc|entries" || true
	python3 "$ROOT/tools/host/envtool.py" verify "$TMP/$f.bin" || true
done

if [ "$FIX" != "--fix" ]; then
	echo "== (read only; pass --fix to repair recoverycmd/bootcmd)"
	echo "== blocks saved in $TMP"
	exit 0
fi

echo "== repairing both copies"
RC='mmc read.p 0x23000000 dtb 0x00100000; mmc read.p 0x25000000 recovery 0x02000000; bootm 0x25000000'
BC='mmc read.p 0x23000000 dtb 0x00100000; mmc read.p 0x25000000 boot     0x02000000; bootm 0x25000000'
for f in env0 env1; do
	python3 "$ROOT/tools/host/envtool.py" set "$TMP/$f.bin" \
		"recoverycmd=$RC" "bootcmd=$BC" "MstarUpgrade_complete=1" >/dev/null
	python3 "$ROOT/tools/host/envtool.py" verify "$TMP/$f.bin" || { echo "   $f: verify failed"; exit 1; }
	echo "   $f: rewritten"
done
$TVSH "/vendor/bin/busybox cat /dev/null >/dev/null" >/dev/null 2>&1 || true

# Push back: hex -> binary on the device, then busybox dd (toybox dd refuses conv=notrunc here).
for pair in "env0 $SKIP_PRIMARY" "env1 $SKIP_BACKUP"; do
	set -- $pair; f=$1; skip=$2
	timeout 60 $ADB -s "$TV" push "$TMP/$f.bin" /data/local/tmp/$f.bin >/dev/null 2>&1
	$TVSH "/vendor/bin/busybox dd if=/data/local/tmp/$f.bin of=/dev/block/mmcblk0 bs=4096 seek=$skip count=16 conv=notrunc 2>&1 | tail -1"
done
$TVSH '/vendor/bin/busybox sync'
echo "== done; power-cycle the box and read the environment again to confirm"
