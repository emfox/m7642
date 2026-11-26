#!/bin/bash
# read-cands.sh [<tag>]
#
# Read the reset-probe record (see init.c: m7642_reset_probe) back from every
# candidate physical page with probeRW, and say which ones survived.
#
# Use after FA[S]T=1 tools/host/run-image.sh <tag> --no-readback: the planted
# records are followed by a sysrq-b reset, so the box comes back to Android on
# its own and this script only has to read the pages.
#
# The point of the exercise: a page that survives a *reset* is the prerequisite
# for turning a hard hang (which cannot panic) into something readable.
set -u
TAG=${1:-rp1}
ADB=/home/emfox/coding/m7642/tools/tv/adb/platform-tools/adb
TV=192.168.10.60:5555
OUT=${OUT:-$HOME/coding/m7642-build/out/$TAG-cands.txt}
RAW="$OUT.raw"

# same order as init.c:reset_cand[]
CANDS="0x23081000 0x23082000 0x23090000 0x24000000 0x28000000 0x3f000000
       0x41700000 0x54400000 0x60000000 0x9d000000 0x180000000 0x1b0000000"

sh_(){ timeout 60 $ADB -s $TV 2>/dev/null shell "su -c '$1'" </dev/null 2>&1 | tr -d '\r'; }

timeout 8 $ADB connect $TV >/dev/null 2>&1
[ "$(sh_ 'getprop sys.boot_completed' | tail -1)" = "1" ] || { echo "ABORT: Android not up"; exit 1; }

timeout 60 $ADB -s $TV push "$HOME/coding/m7642/probes/probeRW/probeRW.ko" \
	/data/local/tmp/probeRW.ko >/dev/null 2>&1

: > "$OUT"; : > "$RAW"
printf '%-14s %-10s %-10s %s\n' PAGE INDEX SENTINEL VERDICT | tee -a "$OUT"
for a in $CANDS; do
	sh_ "rmmod probeRW" >/dev/null 2>&1
	sh_ "rm -f /data/local/tmp/probeRW.out" >/dev/null
	sh_ "insmod /data/local/tmp/probeRW.ko addr=$a len=0x40 op=r" >/dev/null
	sleep 1
	sh_ "rmmod probeRW" >/dev/null      # toybox rmmod: busybox's cannot chdir /lib/modules
	sleep 1
	sh_ "cat /data/local/tmp/probeRW.out" > "$RAW.page"
	cat "$RAW.page" >> "$RAW"

	python3 - "$a" "$RAW.page" <<'PY'
import re, sys, struct
pa = int(sys.argv[1], 16)
b = bytearray()
for line in open(sys.argv[2], errors='replace'):
    m = re.match(r'\s*[0-9a-fA-F]{8,16}:((?:\s+[0-9a-fA-F]{2})+)', line)
    if m:
        b += bytes(int(t, 16) for t in m.group(1).split())
if len(b) < 32:
    print('%-14s %-10s %-10s %s' % (sys.argv[1], '-', '-', 'no data'))
    raise SystemExit
w = struct.unpack_from('<8I', bytes(b), 0)
if w[0] == 0x4d373634 and w[1] == 0x5250524f:
    sent = 'ok' if w[6] == 0xc0dec0de else 'CLOBBERED'
    print('%-14s %-10d %-10s %s' % (sys.argv[1], w[2], sent, 'SURVIVED'))
elif w[0] == 0 and w[1] == 0 and w[6] == 0:
    print('%-14s %-10s %-10s %s' % (sys.argv[1], '-', '-', 'zeroed'))
else:
    print('%-14s %-10s %-10s %s (first words %08x %08x)' %
          (sys.argv[1], '-', '-', 'other data', w[0], w[1]))
PY
done
echo "== raw dumps: $RAW (last page: $RAW.page)"
