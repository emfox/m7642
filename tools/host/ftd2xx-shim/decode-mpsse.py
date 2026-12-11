#!/usr/bin/env python3
"""decode-mpsse.py -- turn the shim's FT_Write capture into readable operations.

Reads lines like

    FT_Write (81): 80 ff fb 80 ff fb 80 fd fb 80 fc fb 11 00 00 92 13 00 ff ...

and walks the FTDI MPSSE command set, printing one line per operation:

    80 value dir   set ADBUS value/direction
    82 value dir   set ACBUS
    1x/3x len data clock data bytes out (len+1 bytes)
    2x/4x len      clock data bytes in  (len+1 bytes)
    8x             misc (loopback, divisor, send-immediate, ...)

It also tracks the ADBUS bit 0 and bit 1 lines (the usual SCL/SDA wiring) and
prints I2C-looking events (start/stop) so the transaction boundaries are visible.
"""

import re
import sys

WRITE_RE = re.compile(r"FT_Write \((\d+)\): ((?:[0-9a-f]{2} ?)+)")

NAMES = {
    0x80: ("set ADBUS low", 2),
    0x82: ("set ACBUS high", 2),
    0x84: ("loopback on", 0),
    0x85: ("loopback off", 0),
    0x86: ("set clock divisor", 2),
    0x87: ("send immediate", 0),
    0x8a: ("disable clock divide by 5", 0),
    0x8b: ("enable clock divide by 5", 0),
    0x8c: ("disable 3-phase clocking", 0),
    0x8d: ("enable 3-phase clocking", 0),
    0x96: ("disable adaptive clocking", 0),
    0x97: ("enable adaptive clocking", 0),
}


def parse(ops):
    """ops: list of (byte, payload_of_len, kind) -> nothing; prints while walking."""
    i = 0
    n = len(ops)
    last_val = last_dir = None
    while i < n:
        b = ops[i][0]
        if b in (0x80, 0x82):
            if i + 2 >= n:
                return
            val, dirt = ops[i + 1][0], ops[i + 2][0]
            name = NAMES[b][0]
            print("  %s: value=%02x dir=%02x" % (name, val, dirt))
            if b == 0x80:
                if last_val is not None:
                    fs = (last_val & 1, (last_val >> 1) & 1)
                    ts = (val & 1, (val >> 1) & 1)
                    if fs[1] and fs[0] == 1 and ts[0] == 0:
                        print("      -> I2C START (SDA falls, SCL high)")
                    if fs[1] and fs[0] == 0 and ts[0] == 1:
                        print("      -> I2C STOP  (SDA rises, SCL high)")
                last_val, last_dir = val, dirt
            i += 3
            continue
        if 0x10 <= b <= 0x1f or 0x30 <= b <= 0x3f:
            if i + 1 >= n:
                return
            ln = ops[i + 1][0] + 1
            data = bytes(x[0] for x in ops[i + 2:i + 2 + ln])
            print("  clock out %d byte(s): %s" % (ln, data.hex(" ")))
            i += 2 + ln
            continue
        if 0x20 <= b <= 0x2f or 0x40 <= b <= 0x4f:
            if i + 1 >= n:
                return
            ln = ops[i + 1][0] + 1
            print("  clock in  %d byte(s)" % ln)
            i += 2
            continue
        if b in NAMES:
            name, extra = NAMES[b]
            if extra:
                args = [x[0] for x in ops[i + 1:i + 1 + extra]]
                print("  %s: %s" % (name, " ".join("%02x" % a for a in args)))
                i += 1 + extra
            else:
                print("  %s" % name)
                i += 1
            continue
        print("  ? %02x (unknown, stopping)" % b)
        return


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else "/dev/stdin"
    limit = int(sys.argv[2]) if len(sys.argv) > 2 else 3
    shown = 0
    for line in open(path, errors="replace"):
        m = WRITE_RE.search(line)
        if not m:
            continue
        payload = bytes.fromhex(m.group(2).replace(" ", ""))
        ops = [(b, b"", "") for b in payload]
        print("== FT_Write %d bytes" % len(payload))
        parse(ops)
        shown += 1
        if shown >= limit:
            break


if __name__ == "__main__":
    main()
