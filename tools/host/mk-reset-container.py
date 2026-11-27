#!/usr/bin/env python3
"""Wrap a tiny bare-metal stub as an Android boot image container (loader test).

mboot loads a boot image by its ANDROID! header: copy kernel_size bytes from
file offset page_size to kernel_addr and jump to kernel_addr (+text_offset).
This builder puts a ~100-byte stub at *container* offset 0x1400000 (PA
0x21680000) whose only job is to record something and/or pulse AEON_SW_RESET.

It answers one question with no kernel, no userspace and no trampoline:
does mboot load and enter what we flash into the recovery slot?

  * box resets ~2 s after power-on  -> the loader path is fine, the fault is in
    our kernel's early boot;
  * nothing happens                 -> mboot never enters our image, and no
    amount of kernel work can help.

The stub goes at container offset 0x1400000, i.e. PA 0x21680000 -- outside
0x20280000..0x21554a00, the region the hand-over copies the factory kernel into.
A stub placed at the start of the container overwrites *itself* while copying,
which looks exactly like "the image never ran".

Two defects that cost whole runs (both found by offline audit 2026-11-27 16:0x,
after ep2/hov3 had already been written into the hand-off as "the next step"):

  1. **Off-by-page_size.**  The Image body starts at container offset page_size,
     so a stub at *file* offset `at` sits at PA kernel_addr + at - page_size,
     while the `bl` computed from it targets kernel_addr + at.  The branch landed
     0x800 bytes past the stub, in zeros.  Fixed by writing the stub at file
     offset page_size + at, which is what "container offset at" means.
  2. **code0 = 0x00000000 = `udf #0`.**  mboot jumps to kernel_addr and executes
     code0 first (that is why the factory image's code0 is a harmless `add` and
     its code1 is the real branch).  An all-zero code0 raises an undefined
     instruction exception before code1 is ever reached.  Now code0 is a `b` to
     the stub, so the image is correct whichever word mboot starts at.

Usage: mk-reset-container.py <stub.bin> <out.img>
"""
import os
import struct
import sys

PAGE = 2048
SIZE = 32 * 1024 * 1024
KERNEL_ADDR = 0x20280000
RAMDISK_ADDR = 0x21280000
TAGS_ADDR = 0x20280100
STUB_AT = 0x1400000


def enc_b_imm26(instr_base, pc, target):
	"""AArch64 b/bl with a 26-bit signed word offset."""
	delta = target - pc
	if abs(delta) >= (1 << 27):
		raise SystemExit("branch out of range: 0x%x" % delta)
	return instr_base | ((delta >> 2) & 0x3FFFFFF)


def main():
	if len(sys.argv) != 3:
		raise SystemExit(__doc__)
	stub = open(sys.argv[1], "rb").read()
	if len(stub) % 4:
		raise SystemExit("stub length %d is not a multiple of 4" % len(stub))
	at = STUB_AT
	stub_file = PAGE + at			# container offset -> file offset
	ksz = (stub_file + len(stub) + PAGE - 1) // PAGE * PAGE
	hdr = bytearray(PAGE)
	hdr[0:8] = b"ANDROID!"
	struct.pack_into("<8I", hdr, 8, ksz, KERNEL_ADDR, 0, RAMDISK_ADDR,
			 0, 0x21180000, TAGS_ADDR, PAGE)
	img = bytearray(hdr) + b"\x00" * at + stub
	img += b"\x00" * (ksz - len(img))
	stub_pa = KERNEL_ADDR + at
	# code0: mboot jumps to kernel_addr, so the first instruction must not fault.
	# A `b` to the stub is deterministic and needs no fall-through assumption.
	struct.pack_into("<I", img, PAGE,
			 enc_b_imm26(0x14000000, KERNEL_ADDR, stub_pa))
	# code1: keep the bl too, in case a loader ever starts at kernel offset 4.
	struct.pack_into("<I", img, PAGE + 4,
			 enc_b_imm26(0x94000000, KERNEL_ADDR + 4, stub_pa))
	img += b"\x00" * (SIZE - len(img))

	# Self-check the invariants the two defects violated, on the bytes that will
	# actually be written (an assertion here is cheaper than a bricked round).
	out = bytes(img)
	page = struct.unpack_from("<I", out, 36)[0]	# ANDROID! header field 7
	assert page == PAGE, page
	ks, ka = struct.unpack_from("<2I", out, 8)[0:2]
	assert ka == KERNEL_ADDR, hex(ka)
	c0, c1 = struct.unpack_from("<2I", out, PAGE)
	for name, w, base, pc in (("code0", c0, 0x14000000, KERNEL_ADDR),
				  ("code1", c1, 0x94000000, KERNEL_ADDR + 4)):
		assert (w & 0xFC000000) == base, "%s is not a b/bl: %#010x" % (name, w)
		imm = w & 0x3FFFFFF
		if imm & 0x2000000:
			imm -= 0x4000000
		tgt = pc + imm * 4
		assert tgt == stub_pa, "%s targets %#x, stub is at %#x" % (name, tgt, stub_pa)
	file_off = PAGE + (tgt - KERNEL_ADDR)
	assert out[file_off:file_off + len(stub)] == stub, "stub is not at its target"
	assert file_off + len(stub) <= ks, "stub runs past kernel_size"
	open(sys.argv[2], "wb").write(out)
	print("wrote %s: kernel_size=%d (%d-byte stub at container+%#x, PA %#x, "
	      "code0=b, code1=bl)" % (sys.argv[2], ksz, len(stub), at, stub_pa))


if __name__ == "__main__":
	main()
