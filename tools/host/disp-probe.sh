#!/bin/sh
# disp-probe.sh -- one display experiment per boot.
#
# The engine accepts a single frame per boot (docs: gop-enable-protocol.md 44),
# so every probe needs a fresh boot and must draw its content before the one
# commit.  This script does: power cycle, wait for ssh, run the given draw
# command, set the window (address + 0x80000), pulse FWR, then stop.
#
# usage: disp-probe.sh "<draw command>" <window-addr> [<lo> <hi>]
#   e.g. disp-probe.sh "memfill4 0x25000000 0x3F4800 0xF800F800" 0x25080000
set -e
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
DRAW=$1
WIN=${2:-0x25080000}
KEY=$HOME/coding/m7642-build/keys/id_m7642
SSH="ssh -F /dev/null -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=8 root@192.168.10.61"

[ -n "$DRAW" ] || { echo "usage: $0 \"<draw command>\" <window-addr>" >&2; exit 2; }

"$ROOT/tools/host/powercycle" >/dev/null 2>&1 || true
i=0
while [ $i -lt 30 ]; do
	sleep 6
	if $SSH true 2>/dev/null; then break; fi
	i=$((i+1))
done
sleep 20

echo "== draw: $DRAW"
$SSH "/root/tools/$DRAW" || $SSH "$DRAW"
echo "== window $WIN"
lo=$(printf "0x%04x" $(( $WIN & 0xffff )) )
hi=$(printf "0x%04x" $(( ($WIN >> 16) & 0xffff )) )
$SSH "/root/tools/riu16 0x1F241204 $lo; /root/tools/riu16 0x1F241208 $hi; /root/tools/riu16 0x1F2411FC 0x0200; /root/tools/riu16 0x1F2411FC 0x0000"
echo "== done (one frame taken)"
