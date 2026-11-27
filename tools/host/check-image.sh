#!/bin/bash
# check-image.sh <img> -- offline audit of an Android boot container against what
# mboot's `bootm` will do with it.  No device needed.  Exits non-zero on any FAIL.
#
# mboot (env bootcmd/recoverycmd) does: read the whole partition to 0x25000000,
# then `bootm 0x25000000`, which copies kernel_size bytes from file offset
# page_size to kernel_addr and jumps to kernel_addr (+text_offset).
#
# So the *first instruction executed* is code0, at file offset page_size, and
# mboot only reaches code1 if code0 falls through.  Both words therefore have to
# be sane, which is exactly what a bare-metal stub container gets wrong:
#   * code0 = 0x00000000 is `udf #0` -- an undefined-instruction exception before
#     code1 is ever reached (ep2/hov3, 2026-11-27);
#   * a stub written at *file* offset 0x1400000 sits at PA kernel_addr+0x13FFF800,
#     while the `bl` targets kernel_addr+0x1400000 (ep2/hov3 again).
# Both make a working loader look broken, so assert on them.
#
# Our normal images additionally rely on:
#   * code1 = bl -> the tramp's `_start_fdt` shim, which records the loader's
#     registers and jumps to primary_entry;
#   * the hand-over stub at container offset 0x1400000 being inside kernel_size
#     and outside the copy region 0x20280000..0x21554a00.
set -u
IMG=${1:?usage: check-image.sh <img>}
export PATH=$HOME/coding/m7642-build/toolchain/gcc13/bin:$PATH
TMP=$(mktemp -d "$HOME/coding/m7642-build/logs/chk-XXXX")
fail=0
STUBS=$(dirname "$0")/../../probes/resetstub
python3 - "$IMG" "$TMP" "$STUBS" <<'PY'
import glob, os, struct, sys
img, tmp, stubdir = sys.argv[1], sys.argv[2], sys.argv[3]
d = open(img, 'rb').read()
print("file      %s (%d bytes)" % (os.path.basename(img), len(d)))
magic = d[:8]
print("magic     %r %s" % (magic, "ok" if magic == b'ANDROID!' else "NOT AN ANDROID IMAGE"))
f = struct.unpack_from('<8I', d, 8)
names = ['kernel_size','kernel_addr','ramdisk_size','ramdisk_addr',
         'second_size','second_addr','tags_addr','page_size']
h = dict(zip(names, f))
for n in names: print("  %-12s 0x%-10x %d" % (n, h[n], h[n]))
ks, ka, ps = h['kernel_size'], h['kernel_addr'], h['page_size']
print("  copy range    file[0x%x:0x%x] -> PA[0x%x:0x%x)" % (ps, ps+ks, ka, ka+ks))
print("  (= container offsets [0:0x%x), PA = kernel_addr + container offset)" % ks)
fails = []
def fail(msg, hint=""):
	fails.append(msg)
	print("  !! FAIL %s%s" % (msg, ("\n           " + hint) if hint else ""))
if ps + ks > len(d):
	fail("kernel_size runs past end of file")
if ps + ks < len(d):
	print("  note: %d trailing bytes are never copied" % (len(d) - (ps + ks)))

def decode(w, pc):
	"""Return (kind, container_offset_of_target)."""
	if (w & 0xFC000000) == 0x14000000:
		kind = 'b'
	elif (w & 0xFC000000) == 0x94000000:
		kind = 'bl'
	else:
		return (None, None)
	imm = w & 0x3FFFFFF
	if imm & 0x2000000:
		imm -= 0x4000000
	return (kind, (pc - ka) + imm * 4)

print("-- entry")
c0, c1 = struct.unpack_from('<2I', d, ps)
for name, w, pc in (("code0", c0, ka), ("code1", c1, ka + 4)):
	kind, off = decode(w, pc)
	if w == 0:
		fail("%s = 0x00000000 = udf #0 (mboot stops here)" % name,
		     "mboot jumps to kernel_addr, so %s is the first instruction executed" % name)
	elif kind:
		pa = ka + off
		file_off = ps + off
		print("  %-6s file[0x%x] = %#010x  %-2s -> container+%#x (PA %#x)" %
		      (name, ps + (0 if name == "code0" else 4), w, kind, off, pa))
		if not (0 <= off < ks):
			fail("%s targets container+%#x, outside kernel_size" % (name, off))
		elif file_off + 4 > len(d) or struct.unpack_from('<I', d, file_off)[0] == 0:
			fail("%s lands on a zero word at container+%#x (PA %#x)" % (name, off, pa),
			     "the stub is not where the branch goes -- check for an off-by-page_size")
		else:
			hit = None
			for b in sorted(glob.glob(os.path.join(stubdir, "*.bin"))):
				blob = open(b, 'rb').read()
				if d[file_off:file_off+len(blob)] == blob:
					hit = os.path.basename(b)
			print("         target starts %s%s" % (d[file_off:file_off+8].hex(),
			      "  == %s" % hit if hit else ""))
	else:
		print("  %-6s file[0x%x] = %#010x  (not a branch: assumes fall-through)" %
		      (name, ps + (0 if name == "code0" else 4), w))

# the hand-over stub, if this container has one at the conventional offset
stub_off = 0x1400000
stub_pa = ka + stub_off
copy_src, copy_len, entry = 0x30000800, 0x12d4a00, 0x21220000
lo, hi = ka, ka + copy_len
blob = d[ps + stub_off: ps + stub_off + 256]
print("-- hand-over stub at container+0x1400000 (PA %#x)" % stub_pa)
if stub_off >= ks:
	fail("hand-over stub is outside kernel_size (mboot will not copy it)")
elif sum(1 for x in blob if x) == 0:
	print("  empty (this is a %s container, not expected to have one)" %
	      ("stub-only" if decode(c0, ka)[0] else "kernel"))
else:
	print("  bytes         %s" % blob[:16].hex())
	print("  copy region   PA[%#x:%#x) -> jump %#x, stub is %s" % (lo, hi, entry,
	      "OUTSIDE (ok)" if stub_pa >= hi else "INSIDE -- the stub overwrites itself"))
	if stub_pa < hi:
		fail("hand-over stub inside the copy region")
open(os.path.join(tmp, "stub.bin"), "wb").write(blob)
open(os.path.join(tmp, "kern.bin"), "wb").write(d[ps:ps+0x40])
open(os.path.join(tmp, "fail"), "w").write("\n".join(fails))
print("-- %s" % ("FAIL (%d)" % len(fails) if fails else "PASS"))
PY
echo "-- entry bytes"
aarch64-buildroot-linux-gnu-objdump -D -b binary -m aarch64 "$TMP/kern.bin" 2>/dev/null | sed -n '6,12p'
if [ -s "$TMP/fail" ]; then
	echo "-- hand-over stub (first 24 instructions of the 256-byte window)"
	aarch64-buildroot-linux-gnu-objdump -D -b binary -m aarch64 "$TMP/stub.bin" 2>/dev/null | sed -n '6,20p'
	fail=1
fi
echo "(work dir $TMP)"
exit $fail
