#!/bin/bash
# Build the post-MMU abort blobs.  Usage: build-postmmu.sh
#
# The tramp hard-codes the physical addresses of boot_args, _stext and _end,
# plus PRIMARY_ENTRY_PA, so they are derived from System.map.  Re-run this
# after every kernel rebuild.
set -eu
cd "$(dirname "$0")"
TC=${TC:-/home/emfox/coding/m7642-build/toolchain/gcc13/bin}
KERNEL=${KERNEL:-/home/emfox/coding/m7642-build/kernel/linux-main}
SYSMAP=${SYSMAP:-$KERNEL/System.map}
KADDR=${KADDR:-0x20280000}
export PATH="$TC:$PATH"

# PRIMARY_ENTRY_PA belongs to the FACTORY kernel, which the handover stub always
# copies to 0x20280000 -- it must not follow KADDR (our kernel's load address).
FACTORY_KADDR=${FACTORY_KADDR:-0x20280000}
DEFS=$(python3 - "$SYSMAP" "$KADDR" "$FACTORY_KADDR" <<'PY'
import sys
syms = {}
for line in open(sys.argv[1]):
    p = line.split()
    if len(p) >= 3:
        syms[p[2]] = int(p[0], 16)
text = syms["_text"]
kaddr = int(sys.argv[2], 16)
fkaddr = int(sys.argv[3], 16)
pa = lambda n: kaddr + syms[n] - text
print("-DBOOT_ARGS_PA=%#x -DIMAGE_START_PA=%#x -DIMAGE_END_PA=%#x "
      "-DKIMAGE_OFFSET=%#x -DPRIMARY_ENTRY_PA=%#x" %
      ((pa("boot_args"), pa("_stext"), pa("_end"),
       text - kaddr, fkaddr + syms["primary_entry"] - text)))
PY
)
# SAVE_VA lives in the image; the handover stub runs with the MMU off, so it
# needs the physical address.  PA = VA - KIMAGE_OFFSET.
# SAVE_VA / TABLE_VA are kernel-image VAs and MUST be passed to the
# assembler.  Pull KIMAGE_OFFSET out of DEFS as a clean token: using
# ${DEFS##*-DKIMAGE_OFFSET=} drags the remaining defines along, the
# arithmetic then fails and silently falls back to a stale constant.
KOFF=$(printf '%s\n' $DEFS | sed -n 's/^-DKIMAGE_OFFSET=//p' | head -1)
KOFF=${KOFF:-0xffffffc05fd80000}
# SAVE/CHECKPOINT storage comes from real .bss symbols (m7642-handover.c).
# They used to be hard-coded (0xffffffc08061a000 / 0xffffffc080601000) because
# those happened to land in .bss at the time.  As the kernel grew they moved
# into .init.data, i.e. into the built-in initramfs, and the stub's boot-time
# save record destroyed 24 bytes of the gzip archive -> unpack_to_rootfs()
# returned "junk within compressed archive" -> panic_show_mem() panicked from an
# async work item in the first millisecond -> silent death with no /init and no
# records (measured 2026-11-28 at VA 0xffffffc08061a610 / PA 0x208b9f96).
resolve_sym(){
	# System.map prints addresses without a 0x prefix; the arithmetic below
	# needs one (a bare token is a python NameError, not a number).
	a=$(awk -v s="$1" '$3 == s { print $1; exit }' "$SYSMAP")
	[ -n "$a" ] && echo "0x$a"
}
SAVE_VA=${SAVE_VA:-$(resolve_sym m7642_handover_save)}
TABLE_VA=${TABLE_VA:-$(resolve_sym m7642_handover_table)}
[ -n "$SAVE_VA" ] || {
	echo "ERROR: m7642_handover_save missing from $SYSMAP" >&2
	echo "       (kernel needs arch/arm64/kernel/m7642-handover.c)" >&2
	exit 1; }
[ -n "$TABLE_VA" ] || {
	echo "ERROR: m7642_handover_table missing from $SYSMAP" >&2; exit 1; }
SAVE_PA=$(python3 -c "print(hex($SAVE_VA - $KOFF))")
TABLE_PA=$(python3 -c "print(hex($TABLE_VA - $KOFF))")
printf 'save %s->%s  table %s->%s  (KOFF=%s)\n' \
       $SAVE_VA $SAVE_PA $TABLE_VA $TABLE_PA $KOFF
# Hard assertion: both blocks must be inside the image, in .bss, and must not
# overlap the built-in initramfs.  This is the check whose absence cost a whole
# afternoon of "the kernel dies before /init".
python3 - "$SYSMAP" "$SAVE_VA" "$TABLE_VA" <<'PYCHK'
import sys
syms = {}
for line in open(sys.argv[1]):
    p = line.split()
    if len(p) == 3:
        syms[p[2]] = (int(p[0], 16), p[1])
text = syms["_text"][0]
end = syms["_end"][0]
ir_s = syms.get("__initramfs_start", (0, ""))[0]
# The initramfs lives in .init.data and that whole section is covered by
# __initramfs_start..__init_end.  An earlier version of this check only looked
# 2 MB past __initramfs_start, while the initramfs is ~5.7 MB on this board, so
# an overlap in the upper half would have gone unnoticed.
ir_e = syms.get("__init_end", (0, ""))[0] or (ir_s + 0x200000 if ir_s else 0)
ir_sz_sym = syms.get("m7642_initramfs_size_probe", (0, ""))[0]
bad = 0
for sym, name, va in (("m7642_handover_save", "save", int(sys.argv[2], 16)),
                      ("m7642_handover_table", "table", int(sys.argv[3], 16))):
    if syms.get(sym, (0, ""))[1] not in ("b", "B"):
        print("ASSERT FAIL: %s is %r, not .bss" % (sym, syms.get(sym, (0, '?'))[1])); bad = 1
    lo, hi = va, va + 0x1000
    if not (text <= lo and hi <= end):
        print("ASSERT FAIL: %s %#x..%#x outside the image" % (name, lo, hi)); bad = 1
    if ir_s and lo < ir_e and hi > ir_s:
        print("ASSERT FAIL: %s %#x..%#x overlaps the initramfs %#x..%#x"
              % (name, lo, hi, ir_s, ir_e)); bad = 1
print("handover storage: save=%#x table=%#x  image=%#x..%#x  initramfs=%#x..%#x"
      % (int(sys.argv[2], 16), int(sys.argv[3], 16), text, end, ir_s, ir_e))
sys.exit(bad)
PYCHK
SYMDEFS=""
i=0
for spec in ${READOUT_SYMS:-}; do
	SYMDEFS="$SYMDEFS -DSYM${i}_VA=$spec"
	i=$((i+1))
	[ $i -ge 8 ] && break
done
STUB_AT=${STUB_AT:-0x1400000}
HANDOVER_PA=$(python3 -c "print(hex($KADDR + $STUB_AT + 0x200))")
DEFS="$DEFS -DHANDOVER_PA=$HANDOVER_PA -DSTUB_AT=$STUB_AT -DSAVE_PA=$SAVE_PA -DSAVE_VA=$SAVE_VA -DTABLE_PA=$TABLE_PA -DTABLE_VA=$TABLE_VA -DCOUNT_N=${COUNT_N:-1} $SYMDEFS"
echo "defs: $DEFS  WORLD_VA=${WORLD_VA:-0}"
# panic-dump entry (see confirmed-facts §34.64); 0 if the symbol is absent
if [ -z "${PANIC_DUMP_VA:-}" ]; then
	PANIC_DUMP_VA=$(awk '$3 == "m7642_panic_dump" { print $1; exit }' "$SYSMAP" 2>/dev/null)
fi
if [ -z "$PANIC_DUMP_VA" ]; then
	echo "ERROR: m7642_panic_dump not found in $SYSMAP" >&2
	echo "       (override with PANIC_DUMP_VA=<addr> or set it to 0 to disable)" >&2
	exit 1
fi
echo "panic dump entry: $PANIC_DUMP_VA"
aarch64-buildroot-linux-gnu-gcc $DEFS -DM7642_PANIC_DUMP_VA=0x${PANIC_DUMP_VA#0x} -DWORLD_VA=${WORLD_VA:-0} -DWDT_MS=${WDT_MS:-0} -c tramp-postmmu.S -o tramp-postmmu.o
# `objcopy -O binary` does NOT apply relocations: any R_AARCH64_* left in the
# tramp keeps its addend-0 encoding, so e.g. a forward `b` becomes `b .` (a
# one-instruction infinite loop) and the image hangs in a way that looks exactly
# like "mboot never entered us".  Refuse to build such a blob.
if readelf -rW tramp-postmmu.o 2>/dev/null | grep -q "R_AARCH64"; then
	echo "build-postmmu: tramp-postmmu.o still has relocations -- objcopy would encode them as 0:" >&2
	readelf -rW tramp-postmmu.o | sed -n "/R_AARCH64/p" | head >&2
	echo "  use a local numeric label (1f/9f) or an absolute expression" >&2
	exit 1
fi
aarch64-buildroot-linux-gnu-gcc -DSAVE_PA=${SAVE_PA:-0x20883000} -c abort-postmmu.S -o abort-postmmu.o
# abort-rung.bin is the plain record+handover stub the fcie build scripts
# patch in for the ctl/paint images; it needs no kernel constants.
aarch64-buildroot-linux-gnu-gcc -c abort-rung.S -o abort-rung.o
for f in tramp-postmmu abort-postmmu abort-rung; do
	aarch64-buildroot-linux-gnu-objcopy -O binary --only-section=.text "$f.o" "$f.bin"
done
# Entry offsets are load-bearing: the image patchers hard-code them.  Assert
# them here and write the one file they should read instead of guessing.
NMOFF() { aarch64-buildroot-linux-gnu-nm tramp-postmmu.o |
	  awk -v s="$1" '$3 == s { print "0x" $1 }'; }
PA_ENTRY=$(NMOFF _start)
KVA_ENTRY=$(NMOFF _start_kva)
FDT_ENTRY=$(NMOFF _start_fdt)
[ $((PA_ENTRY))  -eq 0   ] || { echo "FAIL: _start at $PA_ENTRY, expected 0x0" >&2; exit 1; }
[ $((KVA_ENTRY)) -eq 16  ] || { echo "FAIL: _start_kva at $KVA_ENTRY, expected 0x10" >&2; exit 1; }
[ $((FDT_ENTRY)) -eq 192 ] || { echo "FAIL: _start_fdt at $FDT_ENTRY, expected 0xc0" >&2; exit 1; }
# The blob must live in .text (it has to be executable) but must NOT overlap
# live code: 0x36e000..0x370000 is a genuinely free 8 KB tail, because
# __static_call_text_start == __static_call_text_end == __hyp_text_end == 0x36e000
# (both sections are empty in this config) and _etext is at 0x370000.
# The previous location 0x36c000 clobbered _raw_spin_trylock / _raw_read_lock* /
# queued_spin_lock_slowpath / queued_read_lock_slowpath, which made the FIRST
# page allocation (it takes the zone lock) jump into the blob and hang --
# indistinguishable from a kernel bug until it was audited.
TRAMP_AT=${TRAMP_AT:-0x36e000}
cat > tramp-entries.env <<EOT
# generated by build-postmmu.sh -- do not edit
TRAMP_AT=$TRAMP_AT
TRAMP_PA_ENTRY=$(printf %#x $(( TRAMP_AT + PA_ENTRY )))
TRAMP_KVA_ENTRY=$(printf %#x $(( TRAMP_AT + KVA_ENTRY )))
TRAMP_FDT_ENTRY=$(printf %#x $(( TRAMP_AT + FDT_ENTRY )))
EOT
echo "entries: PA=$(printf %#x $(( TRAMP_AT + PA_ENTRY ))) KVA=$(printf %#x $(( TRAMP_AT + KVA_ENTRY ))) FDT=$(printf %#x $(( TRAMP_AT + FDT_ENTRY )))"
ls -l tramp-postmmu.bin abort-postmmu.bin abort-rung.bin
md5sum tramp-postmmu.bin abort-postmmu.bin abort-rung.bin

# --- post-build check -------------------------------------------------------
# Assemble can silently leave a stale .bin if an earlier step failed, and a
# stale blob means every later measurement is meaningless.  Re-derive the
# SAVE_VA load from the produced binary and compare.
python3 - "$(dirname "$0")/tramp-postmmu.bin" "$SAVE_VA" <<'PY'
import struct, sys
bin_path, save_va = sys.argv[1], int(sys.argv[2], 0)
d = open(bin_path, "rb").read()
# _start_restore begins at 0x500.  It may start with daif masking, so scan the
# first 12 words for the movz/movk/movk/movk sequence that builds SAVE_VA
# instead of assuming a fixed offset.
def imm(w): return (w >> 5) & 0xffff
def is_movz(w): return (w & 0xff800000) == 0xd2800000
def is_movk(w): return (w & 0xff800000) == 0xf2800000
for off in range(0x500, 0x500 + 4 * 12, 4):
    w = struct.unpack_from("<4I", d, off)
    if is_movz(w[0]) and is_movk(w[1]) and is_movk(w[2]) and is_movk(w[3]):
        val = imm(w[0]) | (imm(w[1]) << 16) | (imm(w[2]) << 32) | (imm(w[3]) << 48)
        if val == save_va:
            print("post-build check: SAVE_VA %#x encoded correctly at blob+%#x" % (val, off))
            break
else:
    sys.exit("BUILD FAILED: no movz/movk sequence encoding SAVE_VA=%#x "
             "found near _start_restore (stale tramp-postmmu.bin?)" % save_va)
PY
