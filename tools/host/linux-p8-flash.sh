#!/bin/bash
# linux-p8-flash.sh <image> [--no-reboot]
# Write an image to p8 directly from a currently booted Linux test image.
set -eu
BOARD=${BOARD:-192.168.10.61}
KEY=${KEY:-$HOME/coding/m7642-build/keys/id_m7642}
IMG=${1:?usage: linux-p8-flash.sh <image> [--no-reboot]}
REBOOT=1; [ "${2:-}" = "--no-reboot" ] && REBOOT=0
SSH="ssh -F /dev/null -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=10 root@$BOARD"
TMP=/tmp/next-p8.img
MD5=$(md5sum "$IMG" | cut -d' ' -f1)
$SSH 'insmod /lib/modules/7.4.0+/mstar-fcie.ko 2>/dev/null || true; test -b /dev/mmcblk0p8'
$SSH "cat > $TMP" < "$IMG"
GOT=$($SSH "md5sum $TMP | cut -d' ' -f1")
[ "$GOT" = "$MD5" ] || { echo "transfer md5 mismatch: $GOT != $MD5" >&2; exit 1; }
$SSH "dd if=$TMP of=/dev/mmcblk0p8 bs=1M conv=fsync 2>/dev/null; sync; head -c $(stat -c%s "$IMG") /dev/mmcblk0p8 | md5sum" | tail -1
[ "$REBOOT" = 1 ] && "$HOME/coding/m7642/tools/host/powercycle" >/dev/null 2>&1
