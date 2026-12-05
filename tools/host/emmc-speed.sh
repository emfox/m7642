#!/bin/bash
# emmc-speed.sh [board] -- the one number that matters for the eMMC work.
#
# Writes 16 MiB with conv=fsync (so the time includes the card's program/erase
# wait, not the page cache) and reads 16 MiB back from the boot partition.
# The whole point of the high-speed port is this: ~100 s before, single-digit
# seconds when DDR52/HS200 works.
set -u
BOARD=${1:-192.168.10.61}
KEY=$HOME/coding/m7642-build/keys/id_m7642
ssh -F /dev/null -i "$KEY" -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=12 \
    "root@$BOARD" '
echo "loadavg: $(cut -d" " -f1-3 /proc/loadavg)"
echo "--- write 16 MiB (conv=fsync) ---"
dd if=/dev/zero of=/var/tmp/spd.bin bs=1M count=16 conv=fsync 2>&1 | tail -1
rm -f /var/tmp/spd.bin
echo "--- read 16 MiB from /dev/mmcblk0p8 ---"
dd if=/dev/mmcblk0p8 of=/dev/null bs=1M count=16 iflag=direct 2>&1 | tail -1
' 2>&1 | tail -8
