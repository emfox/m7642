#!/bin/bash
# flash-bootslot.sh <image> [board]
#
# Write an image to the boot partition (mmcblk0p8) from the Debian side, and
# prove it landed.
#
# Why this is not just "scp + dd": this box's eMMC writes at ~150 kB/s, so a
# 16 MB image takes ~100 s, and if the ssh session dies mid-write the partition
# is left half-written -- which boots to the logo and then stops, looking exactly
# like "the kernel hangs".  That happened on 2026-12-05 and cost a rescue flash.
# So:
#   * the dd runs detached on the board, with a completion marker,
#   * we poll that marker instead of trusting the session,
#   * and we read the image back and compare md5 before anyone power cycles.
#
# The read-back doubles as a check that the card took the write at all, which
# is why it is not optional.
set -u

IMG=${1:?usage: flash-bootslot.sh <image> [board]}
BOARD=${2:-192.168.10.61}
KEY=$HOME/coding/m7642-build/keys/id_m7642
PART=/dev/mmcblk0p8            # boot, identified by its stock-image md5 on 2026-12-05
SIZE=$(stat -c%s "$IMG")

ssh_board() {
	ssh -F /dev/null -i "$KEY" -o StrictHostKeyChecking=no \
	    -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=10 \
	    "root@$BOARD" "$@"
}

echo "== image $IMG ($SIZE bytes, md5 $(md5sum "$IMG" | cut -d' ' -f1))"
scp -q -F /dev/null -i "$KEY" -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null "$IMG" "root@$BOARD:/tmp/flash.img" || {
	echo "FAIL: could not copy the image" >&2; exit 1; }

HOST_MD5=$(md5sum "$IMG" | cut -d' ' -f1)
BOARD_MD5=$(ssh_board "md5sum /tmp/flash.img | cut -d' ' -f1") || exit 1
[ "$HOST_MD5" = "$BOARD_MD5" ] || { echo "FAIL: transfer corrupted ($BOARD_MD5)" >&2; exit 1; }
echo "== transferred, md5 matches"

ssh_board "rm -f /tmp/flash.done /tmp/flash.log; \
	nohup sh -c 'dd if=/tmp/flash.img of=$PART bs=1M conv=fsync >/tmp/flash.log 2>&1; \
	sync; echo ok >/tmp/flash.done' >/dev/null 2>&1 &" || exit 1

echo "== writing (detached; ~100 s at this card's speed)"
for i in $(seq 1 40); do
	sleep 5
	if ssh_board "test -f /tmp/flash.done" 2>/dev/null; then
		echo "== dd finished after $((i * 5))s"
		break
	fi
	[ "$i" = 40 ] && { echo "FAIL: dd never finished" >&2; ssh_board 'cat /tmp/flash.log' >&2; exit 1; }
done

ssh_board 'tail -1 /tmp/flash.log'

echo "== read-back check"
BACK=$(ssh_board "head -c $SIZE $PART | md5sum | cut -d' ' -f1")
if [ "$BACK" = "$HOST_MD5" ]; then
	echo "== OK: $PART reads back $BACK"
	echo "== power cycle now: tools/host/powercycle (bootcmd road)"
else
	echo "FAIL: read-back md5 $BACK != $HOST_MD5 -- do NOT power cycle on this image" >&2
	exit 1
fi
