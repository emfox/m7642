#!/bin/sh
# disp-probe -- paint the whole framebuffer with unmistakable solid colours,
# in a printed, timed sequence, so that ONE glance at the panel tells us
# whether the GOP window is really feeding the panel from our buffer.
#
# Usage:
#   disp-probe            # red, green, blue, white, black, 3 s each
#   HOLD=5 disp-probe     # 5 s each
#   disp-probe once red   # paint one colour and exit (leaves the screen as is)
#
# Reading the result (what to report back):
#   "I saw red, then green, then blue"   -> the whole path works
#   "nothing / still logo / still snow"  -> the panel is not reading our buffer
#   "only black, or only white"          -> 32-bit format/alpha is off
#
# It only writes into /dev/fb0 (DRAM).  It never touches a display register.

set -e
FB=${FB:-/dev/fb0}
HOLD=${HOLD:-3}
SZ=$(sed 's/,/*/' /sys/class/graphics/fb0/virtual_size | awk '{print $1*4}')
BLK=/tmp/disp-probe.blk

mkblk() { # $1 = printf escape sequence for one 4-byte ARGB8888 pixel (LE: B G R A)
	: > "$BLK"
	i=0
	while [ $i -lt 256 ]; do printf "$1"; i=$((i + 1)); done > "$BLK"
}

fill() {
	mkblk "$1"
	dd if="$BLK" of="$FB" bs=1024 count=$((SZ / 1024)) conv=notrunc 2>/dev/null
}

colour() {
	case "$1" in
	red)   fill '\000\000\377\377' ;;
	green) fill '\000\377\000\377' ;;
	blue)  fill '\377\000\000\377' ;;
	white) fill '\377\377\377\377' ;;
	black) fill '\000\000\000\000' ;;
	*)     echo "unknown colour: $1" >&2; return 1 ;;
	esac
}

if [ "$1" = "once" ]; then
	colour "${2:-white}"
	echo "painted ${2:-white}; left on screen"
	exit 0
fi

echo "disp-probe: ${HOLD}s per colour, watch the panel now"
for c in red green blue white black; do
	echo "$(date +%H:%M:%S) -> $c"
	colour "$c"
	sleep "$HOLD"
done
colour white
echo "$(date +%H:%M:%S) -> left white"
echo "order was: red green blue white black"
