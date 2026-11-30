#!/bin/bash
# bb-read.sh -- read the black box (media log) back from the set.
#
# Why this exists: a hard hang does not panic, so the DRAM channel (report page
# 0x23081000 + log page 0x23082000) is worthless exactly when it is needed --
# /init must reach its dump for those pages to be filled, and the interesting
# hangs happen before that.  Writes to eMMC are proven on this box, so /init now
# writes every step to the dtb partition *before* performing it.  After the
# hang and a power cycle, Android boots (env self-heal) and this script reads
# the last record back: that record names the step that never returned.
#
# Layout on the medium (mmcblk0p12 = dtb, 1 MiB, the real DTB is ~23 KiB and
# lives at offset 0, so everything below is dead space with a backup in
# ~/coding/m7642-build/backups/dtb.img):
#
#   blk 112..119   p12 scratch for the raw I/O ladder (writes)
#   blk 128..135   m7642_emmc_wtest scratch
#   blk 504        black box header: magic "6BB4", boot counter, ring cursor
#   blk 512..519   m7642_emmc_rdladder "last step" marker
#   blk 520..1031  userspace ring: 512 records x 512 B
#
#   bb-read.sh            pull and decode
#   bb-read.sh --clear    zero the header (ring cursor + boot counter)
#   bb-read.sh --raw FILE decode an already-pulled image instead of pulling
set -u
ROOT=$HOME/coding/m7642
ADB=$ROOT/tools/tv/adb/platform-tools/adb
TV=${TV:-192.168.10.61:5555}
LOGS=$HOME/coding/m7642-build/logs

sh_(){ timeout 60 $ADB -s $TV exec-out "su -c '$1'" </dev/null 2>&1 | tr -d '\r'; }

mode=pull
raw=
case "${1:-}" in
--clear) mode=clear ;;
--raw)   mode=raw; raw=${2:?usage: bb-read.sh --raw <img>} ;;
esac

if [ "$mode" != raw ]; then
	timeout 10 $ADB connect $TV >/dev/null 2>&1
	[ "$(sh_ 'getprop sys.boot_completed' | tail -1)" = "1" ] || {
		echo "bb-read: Android not reachable -- power-cycle the set first"; exit 1; }
fi

if [ "$mode" = clear ]; then
	# Zero only the ring cursor and keep the boot counter: resetting the
	# counter made two different runs both report boot 1, and then their
	# stale ring slots could not be told apart (measured 2026-11-28 --
	# bbf9's dump was mixed with bbf8's).  Slots are re-used round-robin,
	# so the counter is the only thing that dates a record.
	for blk in 504 505; do
		sh_ "/vendor/bin/busybox dd if=/dev/block/by-name/dtb bs=512 skip=$blk count=1 2>/dev/null | /vendor/bin/busybox dd of=/data/local/tmp/h.bin bs=512 count=1 2>/dev/null" >/dev/null
		sh_ "/vendor/bin/busybox dd if=/dev/zero of=/data/local/tmp/z.bin bs=512 count=1 2>/dev/null" >/dev/null
		# magic(4) ver(4) boot(4) next(4) -> keep the first 12 bytes
		sh_ "/vendor/bin/busybox dd if=/data/local/tmp/h.bin of=/data/local/tmp/n.bin bs=1 count=12 2>/dev/null" >/dev/null
		sh_ "/vendor/bin/busybox dd if=/dev/zero of=/data/local/tmp/n.bin bs=1 seek=12 count=4 conv=notrunc 2>/dev/null" >/dev/null
		sh_ "/vendor/bin/busybox dd if=/data/local/tmp/n.bin of=/dev/block/by-name/dtb bs=512 seek=$blk count=1 conv=notrunc 2>/dev/null" >/dev/null
	done
	sh_ 'sync; echo 3 > /proc/sys/vm/drop_caches'
	echo "bb-read: ring cursors reset, boot counters kept"
	exit 0
fi

img=${raw:-$LOGS/bb-$(date +%Y%m%d-%H%M%S).img}
if [ "$mode" = pull ]; then
	echo "== pulling dtb partition blocks 496..1560 (both black box rings)"
	# base64 through the device's own busybox: console-safe, no CRLF damage.
	sh_ "/vendor/bin/busybox dd if=/dev/block/by-name/dtb bs=512 skip=496 count=1065 2>/dev/null | /vendor/bin/busybox base64" \
		| base64 -d >"$img" || { echo "bb-read: pull failed"; exit 1; }
	echo "   $img ($(stat -c%s "$img") bytes)"
fi

python3 - "$img" <<'PY'
import struct, sys, datetime

img = sys.argv[1]
d = open(img, 'rb').read()
BASE = 496                      # first block in the pulled window
MAGIC = 0x3436374d
HDR_MAGIC = 0x42423634
TAGS = {1: 'step', 2: 'rslt', 3: 'text'}

def blk(n):
    o = (n - BASE) * 512
    return d[o:o + 512] if 0 <= o and o + 512 <= len(d) else b''

def hdr(n, who):
    h = blk(n)
    if len(h) < 16:
        print("== %-8s header: window too short" % who); return
    hm, hv, boot, nxt = struct.unpack_from('<IIII', h, 0)
    print("== %-8s header: magic=%s ver=%d boot=%d next=%d" %
          (who, "ok" if hm == HDR_MAGIC else "MISSING/blank", hv, boot, nxt))

hdr(504, "userspace")
hdr(505, "kernel")

rd = blk(512)
if len(rd) >= 16 and struct.unpack_from('<I', rd, 0)[0] == MAGIC:
    m, step, size, ok = struct.unpack_from('<IIII', rd, 0)
    note = rd[16:32].split(b'\0')[0].decode('latin1', 'replace')
    print("== rdladder marker: step=%d size=0x%x ok=%d %s" % (step, size, ok, note))

recs = []
for i in list(range(520, 520 + 512)) + list(range(1032, 1032 + 512)):
    r = blk(i)
    if len(r) < 512 or struct.unpack_from('<I', r, 0)[0] != MAGIC:
        continue
    _, ver, tag, b, seq, ms, ln, _ = struct.unpack_from('<IIIIIIII', r, 0)
    recs.append((b, seq, tag, ms, r[32:32 + min(ln, 480)].decode('latin1', 'replace')))

if not recs:
    print("== ring: EMPTY (nothing was ever logged, or the header was cleared)")
    sys.exit(0)

recs.sort()
print("== %d records, boots %d..%d" % (len(recs), recs[0][0], recs[-1][0]))
for b, seq, tag, ms, text in recs:
    print("  boot %-3d seq %-4d %-4s %7.3fs  %s" %
          (b, seq, TAGS.get(tag, str(tag)), ms / 1000.0, text))

# The interesting line: a step with no result after it in the same boot.
last = {}
for b, seq, tag, ms, text in recs:
    if tag == 1:
        last[b] = (seq, ms, text)
    elif tag == 2:
        last.pop(b, None)
for b, (seq, ms, text) in sorted(last.items()):
    print("\n!! boot %d: step %d never returned: %s" % (b, seq, text))
    print("   (this is where the machine died)")
PY
