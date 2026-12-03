#!/bin/bash
# read-dmesg.sh -- read back the kernel dmesg that /init dumped to PA 0x23082000.
#
# /init dumps dmesg to DRAM and then panic-resets; the factory kernel (Android) can still
# see that page.  IMPORTANT: do not power-cycle between our boot and this read, or the DRAM
# contents are gone.
set -u
BOARD=${BOARD:-192.168.10.61}
ROOT=$HOME/coding/m7642
ADB=$ROOT/tools/tv/adb/platform-tools/adb
KO=$ROOT/probes/probeRW/probeRW.ko
[ -x "$ADB" ] || ADB=$(command -v adb)
OUT=${1:-/home/emfox/coding/m7642-build/dmesg-readback.txt}

timeout 20 "$ADB" connect "$BOARD:5555" >/dev/null 2>&1
if ! timeout 15 "$ADB" shell 'true' >/dev/null 2>&1; then
	echo "not in Android (reboot into Android without cutting power first)" >&2
	exit 1
fi

timeout 60 "$ADB" push "$KO" /data/local/tmp/probeRW.ko >/dev/null 2>&1

rd(){	# rd <addr> <len> <outfile>
	local a=$1 l=$2 o=$3
	timeout 20 "$ADB" shell "su -c 'rmmod probeRW'" >/dev/null 2>&1
	timeout 20 "$ADB" shell "su -c 'rm -f /data/local/tmp/probeRW.out'" >/dev/null 2>&1
	timeout 30 "$ADB" shell "su -c 'insmod /data/local/tmp/probeRW.ko addr=$a len=$l op=r'" >/dev/null 2>&1
	sleep 1
	timeout 20 "$ADB" shell "su -c 'rmmod probeRW'" >/dev/null 2>&1
	sleep 1
	timeout 40 "$ADB" shell "su -c 'cat /data/local/tmp/probeRW.out'" 2>/dev/null | tr -d '\r' > "$o"
}

rd 0x23081000 0x40 "$OUT.hdr"
echo "== report header =="
head -3 "$OUT.hdr"
LEN=$(python3 - "$OUT.hdr" <<'PY'
import re,sys,struct
b=bytearray()
for line in open(sys.argv[1],errors='replace'):
    m=re.match(r'\s*[0-9a-fA-F]{8,16}:((?:\s+[0-9a-fA-F]{2})+)',line)
    if m: b+=bytes(int(t,16) for t in m.group(1).split())
print(struct.unpack_from('<I',bytes(b),0x20)[0] if len(b)>=0x24 else 0)
PY
)
[ "$LEN" -gt 0 ] 2>/dev/null || { echo "no dumped dmesg found (len=0) -- was the box power-cycled?" >&2; exit 1; }
echo "== dmesg length $LEN =="
rd 0x23082000 "$LEN" "$OUT.hex"
python3 - "$OUT.hex" > "$OUT" <<'PY'
import re,sys
b=bytearray()
for line in open(sys.argv[1],errors='replace'):
    m=re.match(r'\s*[0-9a-fA-F]{8,16}:((?:\s+[0-9a-fA-F]{2})+)',line)
    if m: b+=bytes(int(t,16) for t in m.group(1).split())
sys.stdout.write(b.split(b'\0')[0].decode('utf-8','replace'))
PY
echo "== written to $OUT ($(wc -l < "$OUT") lines) =="
grep -iE "macb|mstar|eth" "$OUT" | tail -20
