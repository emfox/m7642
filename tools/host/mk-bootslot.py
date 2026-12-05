#!/usr/bin/env python3
"""Build a boot-partition image that boots our kernel through mboot's bootcmd.

Why this exists: the recoverycmd road (ext4load our.img; bootm) never runs
mboot's display step, so the panel is never lit -- measured 2026-12-05: filling
0x2d100000 or 0x24e00000 with a flat colour changes nothing on screen, while a
cold-boot Android shows a logo two seconds after power-on, i.e. before any
kernel could have drawn it.  So the panel comes up on the bootcmd road only,
and the way to get it is to put our kernel where bootcmd expects it.

What the stock boot partition looks like (backups/partitions/boot-stock-backup.bin,
md5 6272b10dcaf5e9efa40491d87f2c1289):

    ANDROID! header, page_size 0x800, header_version 1,
    kernel_addr 0x20280000, kernel_size 0x12d4a00, ramdisk_size 0 (no ramdisk),
    cmdline "buildvariant=user"

So the only thing that has to change is the kernel blob.  Everything else --
page size, addresses, tags, cmdline -- stays byte-identical to the stock header,
which is the smallest possible deviation from a known-booting image.

The kernel blob is our Image plus the entry stub the factory kernel has at
+0xFA0000 (mk-entry.py documents how that was established):

    +0x000000  Image, unmodified (code1 branches to primary_entry)
    +0xFA0000  mov x0, #0x23000000   (dtb address bootcmd loaded; our kernel
                                      ignores it -- setup.c overrides
                                      __fdt_pointer with the embedded tree)
    +0xFA0004  b primary_entry

usage: mk-bootslot.py <workspace> [out.img]
       (reads <workspace>/build/arch/arm64/boot/Image and System.map)
"""
import os
import struct
import subprocess
import sys

BASE = os.path.expanduser("~/coding/m7642-build")
STOCK = os.path.join(BASE, "backups/partitions/boot-stock-backup.bin")
ENTRY = 0xFA0000
PARTITION = 0x2000000          # bootcmd: mmc read.p ... boot 0x2000000
MOV_X0_DTB = 0xD2A46000        # mov x0, #0x23000000


def symbol(symmap, name):
    for line in open(symmap):
        parts = line.split()
        if len(parts) == 3 and parts[2] == name:
            return int(parts[0], 16)
    raise SystemExit("symbol %s not found in %s" % (name, symmap))


def branch(at, dst):
    disp = dst - at
    assert disp % 4 == 0, "branch not aligned"
    imm = disp // 4
    assert -(1 << 25) <= imm < (1 << 25), "branch out of range"
    return struct.pack("<I", 0x14000000 | (imm & 0x3FFFFFF))


def branch_target(word, at):
    imm = word & 0x3FFFFFF
    if imm & (1 << 25):
        imm -= 1 << 26
    return at + imm * 4


def pad(data, page):
    rem = len(data) % page
    return data if not rem else data + b"\x00" * (page - rem)


def main():
    ws = sys.argv[1] if len(sys.argv) > 1 else "disp1"
    out = sys.argv[2] if len(sys.argv) > 2 else None
    wsd = os.path.join(BASE, "work", ws)
    image = os.path.join(wsd, "build/arch/arm64/boot/Image")
    symmap = os.path.join(wsd, "build/System.map")
    for p in (image, symmap, STOCK):
        if not os.path.exists(p):
            raise SystemExit("missing %s" % p)

    text = symbol(symmap, "_text")
    primary = symbol(symmap, "primary_entry") - text
    img = open(image, "rb").read()
    assert len(img) < ENTRY, "Image %#x does not fit below the +%#x entry stub" % (len(img), ENTRY)

    kernel = bytearray(img) + b"\x00" * (ENTRY - len(img))
    kernel += struct.pack("<I", MOV_X0_DTB) + branch(ENTRY + 4, primary)
    kernel_size = len(kernel)

    # Both entry paths, checked the same way mk-entry.py does.
    code1 = struct.unpack("<I", kernel[4:8])[0]
    assert branch_target(code1, 4) == primary, "Image code1 does not reach primary_entry"
    assert struct.unpack("<I", kernel[ENTRY:ENTRY + 4])[0] == MOV_X0_DTB
    stub = struct.unpack("<I", kernel[ENTRY + 4:ENTRY + 8])[0]
    assert branch_target(stub, ENTRY + 4) == primary, "entry stub does not reach primary_entry"

    stock = open(STOCK, "rb").read()
    hdr = bytearray(stock[:2048])
    page = struct.unpack_from("<I", hdr, 36)[0]
    assert struct.unpack_from("<I", hdr, 16)[0] == 0, "stock boot image gained a ramdisk; revisit"
    assert page in (2048, 4096, 8192, 16384)
    struct.pack_into("<I", hdr, 8, kernel_size)

    body = pad(bytes(hdr), page) + pad(bytes(kernel), page)
    assert len(body) <= PARTITION, "image %#x exceeds the %#x boot partition" % (len(body), PARTITION)

    out = out or os.path.join(BASE, "out", "bootslot-%s.img" % ws)
    open(out, "wb").write(body)

    print("primary_entry at +%#x" % primary)
    print("kernel image      %#x bytes (below the stub: %s)" % (len(img), len(img) < ENTRY))
    print("kernel blob       %#x bytes, code1 %#010x -> +%#x, stub -> +%#x"
          % (kernel_size, code1, branch_target(code1, 4), branch_target(stub, ENTRY + 4)))
    print("boot partition   %#x of %#x used (page %#x)" % (len(body), PARTITION, page))
    print(subprocess.run(["md5sum", out], capture_output=True, text=True).stdout.strip())


if __name__ == "__main__":
    main()
