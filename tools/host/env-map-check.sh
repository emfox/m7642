#!/bin/bash
# env-map-check.sh -- is the block we write the same block mboot reads?
#
# We know: writes to the whole-disk device (/dev/block/mmcblk0 at 0x9e0000) are
# silently dropped, while writes through the MPOOL partition device
# (/dev/block/mmcblk0p2 at 0x2E0000) do land.  Both reads appear to show the same
# environment -- but after fixing recoverycmd through p2 the ladder still failed,
# so before touching another image: compare the two views byte for byte, for both
# copies (primary 0x9e0000/0x2E0000 and backup 0x9f0000/0x2F0000).
set -u
TVSH=$HOME/coding/m7642/tools/host/tvsh.sh

echo "== primary copy"
echo -n "  MPOOL seek=736    : "; $TVSH 'dd if=/dev/block/by-name/MPOOL bs=4096 skip=736 count=16 2>/dev/null | md5sum'
echo -n "  mmcblk0 @0x9e0000 : "; $TVSH 'dd if=/dev/block/mmcblk0 bs=4096 skip=2528 count=16 2>/dev/null | md5sum'
echo "== backup copy"
echo -n "  MPOOL seek=752    : "; $TVSH 'dd if=/dev/block/by-name/MPOOL bs=4096 skip=752 count=16 2>/dev/null | md5sum'
echo -n "  mmcblk0 @0x9f0000 : "; $TVSH 'dd if=/dev/block/mmcblk0 bs=4096 skip=2544 count=16 2>/dev/null | md5sum'
echo "== the four keys, as seen through p2 (the path that accepts writes)"
$TVSH 'for s in 736 752; do echo "  --- copy at MPOOL+$s"; dd if=/dev/block/by-name/MPOOL bs=4096 skip=$s count=16 2>/dev/null | strings | grep -E "^(recoverycmd|bootcmd|stagecmd|WDT_ENABLE|MstarUpgrade_complete)="; done'
