#!/usr/bin/env python3
"""Convert the probeRW hex dumps in artifacts/disasm into disassembly.

The project's vendor artefacts are memory dumps ("ffffff80xxxxxxxx: fd 7b b6 a9 ...").
This turns one of them into a binary and then into aarch64 assembly, so the vendor
kernel's USB stack can be compared function by function with mainline.
"""
import re, subprocess, sys, os

def convert(src, out_asm):
    data = bytearray()
    base = None
    for line in open(src):
        m = re.match(r'^([0-9a-f]{16}):\s+(.*)$', line.strip())
        if not m:
            continue
        addr = int(m.group(1), 16)
        if base is None:
            base = addr
        for b in m.group(2).split():
            data.append(int(b, 16))
    if base is None:
        sys.exit("no dump lines in %s" % src)
    binp = os.path.splitext(src)[0] + '.bin'
    open(binp, 'wb').write(data)
    with open(out_asm, 'w') as f:
        subprocess.run(['aarch64-buildroot-linux-gnu-objdump', '-D', '-b', 'binary',
                        '-m', 'aarch64', binp], stdout=f, stderr=subprocess.DEVNULL)
    print("%s -> %s (%d bytes, base %#x)" % (src, out_asm, len(data), base))

if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit("usage: dump2asm.py <dump.txt> <out.asm>")
    convert(sys.argv[1], sys.argv[2])
