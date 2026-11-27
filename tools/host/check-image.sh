#!/bin/bash
# check-image.sh <img> -- offline audit of an Android boot container against what
# mboot's `bootm` will do with it.  No device needed.
#
# mboot (env bootcmd/recoverycmd) does: read the whole partition to 0x25000000,
# then `bootm 0x25000000`, which copies kernel_size bytes from file offset
# page_size to kernel_addr and jumps to kernel_addr (+text_offset).
#
# Our container additionally relies on:
#   * the stub at container offset 0x1400000 (PA kernel_addr+0x1400000) doing the
#     hand-over: it copies the *staged* factory kernel (env stagecmd puts the boot
#     partition at 0x30000000) from 0x30000800 to 0x20280000 and jumps 0x21220000;
#   * that stub being inside kernel_size, and outside the copy region
#     0x20280000..0x21554a00;
#   * the entry patch at offset 4 pointing inside the image.
set -u
IMG=${1:?usage: check-image.sh <img>}
export PATH=$HOME/coding/m7642-build/toolchain/gcc13/bin:$PATH
TMP=$(mktemp -d "$HOME/coding/m7642-build/logs/chk-XXXX")
python3 - "$IMG" "$TMP" <<'PY'
import struct, sys, os
img, tmp = sys.argv[1], sys.argv[2]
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
if ps + ks > len(d): print("  !! kernel_size runs past end of file")
# the entry word: code1 lives at *kernel* offset 4, i.e. file page_size + 4
w = struct.unpack_from('<I', d, ps + 4)[0]
bl = (w >> 26) == 0x25
# code1 sits at kernel offset 4, so target = 4 + imm26*4 (in container offsets)
tgt = (4 + (((w & 0x3ffffff) << 2))) if bl else None
print("entry word     file[0x%x] = 0x%08x  %s" % (ps + 4, w,
      ("bl -> container+0x%x (PA 0x%x)" % (tgt, ka + tgt)) if bl else "NOT a bl"))
# hand-over stub: at container offset 0x1400000 by convention
stub_off = 0x1400000
inside = stub_off < ks
print("stub at        container+0x1400000 -> PA 0x%x  inside kernel_size: %s" %
      (ka + stub_off, inside))
blob = d[ps+stub_off: ps+stub_off+256]
print("stub bytes     %s" % blob[:16].hex())
open(os.path.join(tmp, "stub.bin"), "wb").write(blob)
# hand-over assumptions
copy_src, copy_len, entry = 0x30000800, 0x12d4a00, 0x21220000
lo, hi = ka, ka + copy_len
print("hand-over      copy 0x%x..0x%x -> 0x%x..0x%x, jump 0x%x" %
      (copy_src, copy_src+copy_len, ka, ka+copy_len, entry))
stub_pa = ka + stub_off
print("stub vs copy   %s" % ("OUTSIDE copy region (ok)" if stub_pa >= hi else "INSIDE copy region -- the stub overwrites itself"))
PY
echo "-- entry / stub disassembly"
python3 - "$IMG" "$TMP" <<'PY'
import struct, sys
img, tmp = sys.argv[1], sys.argv[2]
d = open(img,'rb').read()
ks = struct.unpack_from('<I', d, 8)[0]
open(tmp+"/kern.bin","wb").write(d[0x800:0x800+min(ks, 0x400)])
PY
aarch64-buildroot-linux-gnu-objdump -D -b binary -m aarch64 --start-address=0 --stop-address=0x20 "$TMP/kern.bin" 2>/dev/null | sed -n '6,14p'
echo "-- hand-over stub"
aarch64-buildroot-linux-gnu-objdump -D -b binary -m aarch64 "$TMP/stub.bin" 2>/dev/null | sed -n '6,26p'
echo "(work dir $TMP)"
