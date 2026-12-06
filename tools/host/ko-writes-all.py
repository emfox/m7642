#!/usr/bin/env python3
"""ko-writes-all.py -- extract *every* MMIO write (byte/half/word) from a vendor .ko.

Why this exists (2026-12-06):
  tools/host/ko-writes.py only matched `strh` whose value came from `mov #imm`, and
  only for a hard-coded page whitelist (0x240/0x260/0x262/...).  That silently
  dropped the whole byte-wide register layer -- including the SC/mixer "which source
  feeds the main window" knobs, which are `ldrb -> and/orr -> strb`.

How addresses are recovered (vendor convention, see display-vendor-seq.md §1.2):
  RIU base pointer is loaded from a literal pool  -> label "RIU" (= 0x1F000000)
  <some struct>+page,lsl#12                        -> label "ptr" (absolute unknown)
  Only `add xD, xS, #0x<page>, lsl #12` with 0x100 <= page <= 0xbff starts/keeps a
  register window; everything else is treated as ordinary memory and not reported.

Usage:
  ko-writes-all.py <ko> [--func NAME] [--page 0x205] [--width b|h|w] [--limit N]
"""
import re
import subprocess
import sys

NM = '/home/emfox/coding/m7642-build/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-nm'
OD = '/home/emfox/coding/m7642-build/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-objdump'
RIU_PA = 0x1F000000

RE_INSN = re.compile(r'^\s*([0-9a-f]+):\s+[0-9a-f]+\s+(\S+)\s*(.*)$')
RE_FUNC = re.compile(r'^([0-9a-f]+) <([^>]+)>:')
RE_IMM = re.compile(r'^(w\d+|x\d+), #0x([0-9a-f]+)$')
RE_IMMK = re.compile(r'^(w\d+|x\d+), #0x([0-9a-f]+), lsl #(\d+)$')
RE_LSL12 = re.compile(r'^(x\d+), (x\d+), #0x([0-9a-f]+), lsl #12$')
RE_ADD = re.compile(r'^(x\d+), (x\d+), #0x([0-9a-f]+)$')
RE_ADD_IDX = re.compile(r'^(x\d+), (x\d+), (?:[wx]\d+)(?:, (?:uxtw|lsl) #?\d+)?$')
RE_LD = re.compile(r'^(?:ldr|ldrb|ldrh|ldrsb|ldrsw|ldur)\s+([wx]\d+), (.*)$')
RE_ST = re.compile(r'^([wx]\d+), \[(x\d+)(?:, #(\d+))?\]$')
RMW_OPS = {'and', 'orr', 'eor', 'bic', 'bfi', 'ubfiz', 'ubfx'}


class Fn:
    def __init__(self, name):
        self.name = name
        self.base = {}       # xN -> ('RIU'|'ptr', offset)
        self.prov = {}       # xN -> 'lit' | 'mem' | 'other'
        self.imm = {}        # wN/xN -> int
        self.lastop = {}     # wN -> last producing op
        self.loaded = set()  # wN that came out of a load

    def mmio_tuple(self, rn, disp):
        b = self.base.get(rn)
        if not b:
            return None
        if b[1] is None:
            return (b[0], None)
        return (b[0], b[1] + disp)


def main(argv):
    ko = argv[1]
    want_func = want_page = want_width = None
    limit = 60
    i = 2
    while i < len(argv):
        if argv[i] == '--func':
            want_func = argv[i + 1]
        elif argv[i] == '--page':
            want_page = int(argv[i + 1], 16)
        elif argv[i] == '--width':
            want_width = argv[i + 1]
        elif argv[i] == '--limit':
            limit = int(argv[i + 1])
        i += 2

    nm = subprocess.run([NM, ko], capture_output=True, text=True).stdout
    names = {}
    for line in nm.splitlines():
        p = line.split()
        if len(p) == 3 and p[1] in 'tT':
            names[int(p[0], 16)] = p[2]

    dis = subprocess.run([OD, '-d', ko], capture_output=True, text=True).stdout
    cur = None
    hits = []
    stats = {'b': 0, 'h': 0, 'w': 0}

    for line in dis.splitlines():
        m = RE_FUNC.match(line)
        if m:
            cur = Fn(names.get(int(m.group(1), 16), m.group(2)))
            continue
        m = RE_INSN.match(line)
        if not m or cur is None:
            continue
        ia = int(m.group(1), 16)
        op = m.group(2)
        args = m.group(3).split('//')[0].strip()

        if op in ('ldr', 'ldrb', 'ldrh', 'ldrsb', 'ldrsw', 'ldur'):
            mm = RE_LD.match(op + ' ' + args)
            if not mm:
                continue
            rt, rest = mm.group(1), mm.group(2)
            if rest.startswith('['):
                # ldr xD, [xS] where xS itself came from a literal pool == deref of a
                # *global variable*; the vendor keeps the RIU base pointer there.
                src = rest[1:].rstrip(']').split(',')[0].strip()
                if cur.prov.get(src) == 'lit':
                    cur.prov[rt] = 'glob'
                else:
                    cur.prov[rt] = 'mem'
            else:
                cur.prov[rt] = 'lit'          # literal-pool load (address of a global)
            cur.loaded.add(rt)
            cur.lastop[rt] = op
            continue

        if op == 'add':
            mm = RE_LSL12.match(args)
            if mm:
                dst, src, page = mm.group(1), mm.group(2), int(mm.group(3), 16)
                if 0x100 <= page <= 0xBFF:
                    pr = cur.prov.get(src)
                    label = 'G' if pr == 'glob' else ('RIU' if pr == 'lit' else 'ptr')
                    prev = cur.base.get(src)
                    cur.base[dst] = (label, page << 12)
                    cur.prov[dst] = 'other'
                else:
                    cur.base.pop(dst, None)
                continue
            mm = RE_ADD.match(args)
            if mm:
                dst, src, imm = mm.group(1), mm.group(2), int(mm.group(3), 16)
                if src in cur.base and cur.base[src][1] is not None:
                    cur.base[dst] = (cur.base[src][0], cur.base[src][1] + imm)
                elif src in cur.base:
                    cur.base[dst] = (cur.base[src][0], None)
                else:
                    cur.base.pop(dst, None)
                continue
            mm = RE_ADD_IDX.match(args)
            if mm:
                dst, src = mm.group(1), mm.group(2)
                if src in cur.base:
                    cur.base[dst] = (cur.base[src][0], None)
                else:
                    cur.base.pop(dst, None)
                continue
            continue

        if op in ('mov', 'movz'):
            mm = RE_IMM.match(args)
            if mm:
                cur.imm[mm.group(1)] = int(mm.group(2), 16)
                cur.lastop[mm.group(1)] = 'mov'
            continue
        if op == 'movk':
            mm = RE_IMMK.match(args)
            if mm:
                rt, v, sh = mm.group(1), int(mm.group(2), 16), int(mm.group(3))
                cur.imm[rt] = (cur.imm.get(rt, 0) & ~(0xFFFF << sh)) | (v << sh)
                cur.lastop[rt] = 'movk'
            continue

        if op.startswith('str'):
            mm = RE_ST.match(args)
            if mm:
                rt, rn, disp = mm.group(1), mm.group(2), int(mm.group(3) or 0)
                t = cur.mmio_tuple(rn, disp)
                if t is not None:
                    width = {'strb': 'b', 'strh': 'h', 'str': 'w'}.get(op, 'w')
                    if cur.lastop.get(rt) in ('mov', 'movk') and rt in cur.imm:
                        val = '0x%x' % cur.imm[rt]
                    elif cur.lastop.get(rt) in RMW_OPS or rt in cur.loaded:
                        val = 'RMW'
                    else:
                        val = '?'
                    hits.append((cur.name, width, t, val, ia))
                    stats[width] += 1
                continue

        dst = args.split(',')[0].strip()
        if re.match(r'^[wx]\d+$', dst):
            cur.lastop[dst] = op
            if op in RMW_OPS:
                cur.imm.pop(dst, None)

    if want_func:
        hits = [h for h in hits if h[0] == want_func]
    if want_width:
        hits = [h for h in hits if h[1] == want_width]
    if want_page is not None:
        def pg(t):
            if t[1] is None:
                return None
            return t[1] >> 12
        hits = [h for h in hits if pg(h[2]) == (want_page >> 12)]

    def fmt(t):
        lbl, off = t
        if off is None:
            return '%s+idx' % lbl
        if lbl in ('RIU', 'G'):
            return '0x%08x' % (RIU_PA + off)
        return 'ptr+0x%06x' % off

    print('# stores by width: b=%d h=%d w=%d' % (stats['b'], stats['h'], stats['w']))
    print('# selected: %d' % len(hits))
    for func, width, t, val, ia in hits[:limit]:
        print('%-42s %s %-14s %-10s @%x' % (func[:42], width, fmt(t), val, ia))


if __name__ == '__main__':
    main(sys.argv)
