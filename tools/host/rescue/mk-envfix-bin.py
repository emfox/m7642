#!/usr/bin/env python3
"""Rebuild the rescue package with a *fixed* mboot environment script.

The 2026-11-27 rescue package (backups/fix/rescue-fast.bin) ends its script with

    setenv bootcmd     ... recovery/boot 0x02000000; bootm 0x25000000
    setenv recoverycmd ... recovery 0x02000000; bootm 0x25000000
    setenv WDT_ENABLE 0
    saveenv

i.e. it overwrites recoverycmd with a version that does *not* run `stagecmd`.
Our images' hand-over stub copies the staged factory kernel from 0x30000800 to
0x20280000 and enters it (probes/handoff/abort-postmmu.S); without `run
stagecmd` that area holds garbage, so every image we boot stops at mboot's logo
with no adb -- which is what happened after the first rescue today.

This tool keeps the package byte-identical except for the 16 KiB script block
(same payload offsets, so mboot's filepartload lines stay valid) and recomputes
the header CRC in the 32-byte trailer.

Usage: mk-envfix-bin.py <in.bin> <out.bin>
"""
import struct
import sys
import zlib

HEADER = 0x4000
MAGIC = b"12345678"

RC = ("mmc erase.p misc; mmc read.p 0x23000000 dtb 0x100000; "
      "mmc read.p 0x25000000 recovery 0x2000000; run stagecmd; "
      "bootm 0x25000000")


def main():
	if len(sys.argv) != 3:
		raise SystemExit(__doc__)
	src, dst = sys.argv[1], sys.argv[2]
	d = bytearray(open(src, "rb").read())

	old = d[:HEADER].split(b"\xff")[0].decode("latin1").splitlines()
	# keep everything that writes partitions; replace the env section
	keep = []
	for line in old:
		s = line.strip()
		if not s or s.startswith("#"):
			continue
		if s.startswith("%") or s.startswith("setenv") or s.startswith("saveenv"):
			continue
		keep.append(line)

	lines = old[:4]                      # the four comment lines, verbatim
	# partition writes first (misc erase, dtb, recovery, boot), as before
	for line in keep:
		lines.append(line)
	# then the environment: recoverycmd must run stagecmd (documented working
	# value, 126 chars -- longer strings hang this bootloader)
	lines += [
		"setenv bootcmd mmc read.p 0x23000000 dtb 0x00100000\\; "
		"mmc read.p 0x25000000 boot 0x02000000\\; bootm 0x25000000",
		"setenv recoverycmd " + RC.replace("dtb 0x100000", "dtb 0x00100000")
			.replace("recovery 0x2000000", "recovery 0x02000000"),
		"setenv WDT_ENABLE 0",
		"saveenv",
	]
	header = ("\n".join(lines) + "\n% <- this is end of script symbol\n").encode()
	if len(header) > HEADER:
		raise SystemExit("script no longer fits in 16 KiB")
	header += b"\xff" * (HEADER - len(header))
	d[:HEADER] = header

	# trailer: MAGIC | crc32(header) | tag | header[:16]
	if bytes(d[-32:-24]) != MAGIC:
		raise SystemExit("input does not end with the expected trailer magic")
	old_crc = struct.unpack("<I", d[-24:-20])[0]
	was = zlib.crc32(open(src, "rb").read()[:HEADER]) & 0xFFFFFFFF
	if old_crc != was:
		raise SystemExit("input header CRC does not match its trailer -- refusing")
	struct.pack_into("<I", d, len(d) - 24, zlib.crc32(header) & 0xFFFFFFFF)
	d[-16:] = header[:16]
	open(dst, "wb").write(bytes(d))
	print("wrote %s (%d bytes)" % (dst, len(d)))
	print("recoverycmd =", RC, "(%d chars)" % len(RC))


if __name__ == "__main__":
	main()
