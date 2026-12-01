#!/bin/sh
# Reboot the board into OUR kernel again without flashing.
#
# mboot only needs the "boot-recovery" command in the misc partition: that selects
# the recovery path, whose recoverycmd ext4loads our kernel from
# /local/root/boot/our.img (= /boot/our.img in Debian).  Its first command erases
# the BCB, so it must be re-armed for every boot.  ~90-140 s round trip; no adb.
# The modules come from /data/local/kmods when present, so this is also the way to
# pick up a freshly pushed .ko without touching the image.
set -e
BOARD=${BOARD:-192.168.10.61}
KEY=${KEY:-$HOME/coding/m7642-build/keys/id_m7642}
SSH="ssh -F /dev/null -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=8"

ssh_run() { $SSH root@$BOARD "$1"; }

if ! ping -c1 -W2 "$BOARD" >/dev/null 2>&1; then
	echo "board not reachable; nothing to do" >&2
	exit 1
fi
if ! ssh_run 'grep -q . /etc/debian_version' 2>/dev/null; then
	echo "not in Debian (Android?) -- use tools/host/run-image.sh instead" >&2
	exit 1
fi

ssh_run 'printf boot-recovery | dd of=/dev/mmcblk0p6 bs=1 conv=notrunc 2>/dev/null; sync' >/dev/null
echo "armed; power cycling"
"$(dirname "$0")/powercycle" >/dev/null 2>&1 || true
for i in $(seq 1 30); do
	sleep 5
	if ssh_run 'true' 2>/dev/null; then
		echo "back in Debian after $((i * 5))s"
		exit 0
	fi
done
echo "did not come back within 150s" >&2
exit 1
