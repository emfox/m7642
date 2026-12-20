#!/bin/bash
# serial-capture.sh — capture the TV's HDMI2 debug UART (verified 2026-12-20).
#
# Hardware: HDMI2 pins 2/14/17 -> FT2232 debug board channel B.
#   Host side : /dev/ttyUSB1 at 115200 8N1   (channel A, /dev/ttyUSB0, is silent)
#   USB id    : 0403:6010, vendor-specific interfaces ("Mstar USB Debug Tool")
#   Driver    : sudo modprobe ftdi_sio     (load this first; it binds both interfaces)
#
# Run on the HOST (not in the sandbox; it needs /dev/ttyUSB* and the Mi Home session):
#   tools/host/serial-capture.sh -t 120
#   tools/host/serial-capture.sh -t 120 --powercycle   # cold boot with capture
#
# Output: ~/coding/m7642-build/logs/serial-<timestamp>/uart.bin (raw) + uart.txt (strings)
# --powercycle cuts the TV's mains socket and presses IR POWER (tools/host/powercycle).
# It never flashes anything. The script only reads the UART; it never writes to the TV.
#
# The ISP programmer used on 12-20 is also 0403:6010 "Mstar USB Debug Tool". If this is
# that same board, ftdi_sio occupies it: sudo modprobe -r ftdi_sio before the ISP Utility.
set -u

PORT=${PORT:-/dev/ttyUSB1}
BAUD=${BAUD:-115200}
SECS=${SECS:-120}
POWERCYCLE=0
OUT=""

while [ $# -gt 0 ]; do
	case "$1" in
		-p) PORT=$2; shift 2 ;;
		-b) BAUD=$2; shift 2 ;;
		-t) SECS=$2; shift 2 ;;
		-o) OUT=$2; shift 2 ;;
		--powercycle) POWERCYCLE=1; shift ;;
		-h|--help) sed -n '1,25p' "$0"; exit 0 ;;
		*) echo "unknown argument: $1" >&2; exit 2 ;;
	esac
done

[ -c "$PORT" ] || {
	echo "not a character device: $PORT" >&2
	echo "  sudo modprobe ftdi_sio; ls -l /dev/ttyUSB*" >&2
	exit 1
}

[ -n "$OUT" ] || OUT=$HOME/coding/m7642-build/logs/serial-$(date +%Y%m%d-%H%M%S)
mkdir -p "$OUT"

sudo -n stty -F "$PORT" "$BAUD" cs8 -cstopb -parenb raw -echo || {
	echo "cannot configure $PORT (passwordless sudo needed?)" >&2
	exit 1
}

echo "port=$PORT baud=$BAUD seconds=$SECS out=$OUT"
sudo timeout "$SECS" cat "$PORT" > "$OUT/uart.bin" 2>"$OUT/uart.err" &
CAP=$!
sleep 1

if [ "$POWERCYCLE" = 1 ]; then
	echo "powercycling the TV (cold boot) ..."
	if ! ( cd "$(dirname "$0")/../.." && tools/host/powercycle ) > "$OUT/powercycle.log" 2>&1; then
		echo "powercycle failed; see $OUT/powercycle.log" >&2
		cat "$OUT/powercycle.log" >&2
	fi
fi

echo "capturing ${SECS}s ..."
sleep "$SECS"
wait "$CAP" 2>/dev/null

SIZE=$(stat -c%s "$OUT/uart.bin" 2>/dev/null || echo 0)
echo "captured $SIZE bytes -> $OUT/uart.bin"
if [ "$SIZE" -gt 0 ]; then
	strings -a "$OUT/uart.bin" > "$OUT/uart.txt" 2>/dev/null || true
	echo "--- first lines:"
	head -20 "$OUT/uart.txt"
else
	echo "no data. Check the cable/pins, 115200 8N1, and that the TV was actually power-cycled."
fi
