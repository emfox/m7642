#!/usr/bin/env python3
"""Wrap a tiny bare-metal stub as an Android boot image container (loader test).

mboot loads a boot image by its ANDROID! header: copy kernel_size bytes from
file offset page_size to kernel_addr and jump there.  Our normal images put a
21 MB container there; this one puts a 56-byte stub whose only job is to pulse
AEON_SW_RESET (probes/resetstub/minimal.S).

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


def main():
	if len(sys.argv) != 3:
		raise SystemExit(__doc__)
	stub = open(sys.argv[1], "rb").read()
	at = STUB_AT
	ksz = (at + len(stub) + PAGE - 1) // PAGE * PAGE
	hdr = bytearray(PAGE)
	hdr[0:8] = b"ANDROID!"
	struct.pack_into("<8I", hdr, 8, ksz, KERNEL_ADDR, 0, RAMDISK_ADDR,
			 0, 0x21180000, TAGS_ADDR, PAGE)
	img = bytearray(hdr) + b"\x00" * (at - PAGE) + stub
	img += b"\x00" * (ksz - len(img))
	# code1 (kernel offset 4) must branch to the stub, otherwise mboot jumps to
	# kernel_addr and executes the zero page -- which looks exactly like "the
	# loader never entered our image" (that mistake invalidated hov1/hov2).
	pc = KERNEL_ADDR + 4
	tgt = KERNEL_ADDR + at
	delta = tgt - pc
	if abs(delta) >= (1 << 27):
		raise SystemExit("bl out of range: 0x%x" % delta)
	struct.pack_into("<I", img, PAGE + 4, 0x94000000 | ((delta >> 2) & 0x3FFFFFF))
	img += b"\x00" * (SIZE - len(img))
	open(sys.argv[2], "wb").write(bytes(img))
	print("wrote %s: kernel_size=%d (%d-byte stub)" % (sys.argv[2], ksz, len(stub)))


if __name__ == "__main__":
	main()
