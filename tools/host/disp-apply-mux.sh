#!/bin/bash
# disp-apply-mux.sh -- set the SC source-select pair to the values Android uses.
#
# Measured on Android 9 (probe20, 2026-12-06 23:2x):
#   0x1F201754 = 0x000C   -> main-window ip mux [5:2] = 3
#   0x1F205C04 = 0x0630   -> window/port [7:4] = 3, plus bits 9,10
# Every earlier attempt used a different pair, so the pair itself was never tried.
#
# usage: disp-apply-mux.sh [mux-hex] [win-hex] [--exact]
#   default writes only the two fields, preserving the other bits (one variable).
#   --exact also sets 0x1F205C04's bits 9,10 to match Android byte for byte.
set -u
KEY=$HOME/coding/m7642-build/keys/id_m7642
BOARD=192.168.10.61
SSH="ssh -F /dev/null -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=8 root@$BOARD"
MUX=${1:-0x000C}
WIN=${2:-0x0030}
EXACT=${3:-}
R=/root/tools/riu16

$SSH 'true' 2>/dev/null || { echo "board not on our Debian (ssh failed)"; exit 1; }

echo "== before"
$SSH "$R 0x1F201754; $R 0x1F205C04; $R 0x1F260018; $R 0x1F2405F8" 2>&1 | sed 's/^/   /'

# save for rollback
$SSH "cat > /root/mux-backup.txt <<'X'
$($SSH "$R 0x1F201754" | tr -d '\r')
$($SSH "$R 0x1F205C04" | tr -d '\r')
X" >/dev/null 2>&1

echo "== writing mux pair: 0x1F201754 <- $MUX , 0x1F205C04 <- $WIN"
$SSH "$R 0x1F201754 $MUX; $R 0x1F205C04 $WIN" 2>&1 | sed 's/^/   /'

if [ "$EXACT" = "--exact" ]; then
	echo "== also setting 0x1F205C04 bits 9,10 (Android has 0x600 there)"
	$SSH "$R 0x1F205C04 0x0600 --orb" 2>&1 | sed 's/^/   /'
fi

echo "== after"
$SSH "$R 0x1F201754; $R 0x1F205C04; $R 0x1F264040" 2>&1 | sed 's/^/   /'
echo "== now look at the panel: is the top-left quadrant red?"
echo "== rollback: tools/host/disp-apply-mux.sh 0x0000 0x0000   (or read /root/mux-backup.txt)"
