#!/usr/bin/env python3
"""decode-bits.py -- reconstruct I2C transactions from a shim capture by tracking
                     the two bus lines, without trusting the command framing.

The tool's MPSSE encoding turned out not to follow FTDI AN108 (see README §10: a
41-byte write stops parsing after 32), so instead of parsing commands this walks
the byte stream as *line activity*:

  * 0x80 v d  -- ADBUS value/direction, so SDA = bit1, SCL = bit0 of v
  * any other byte -- eight serial bits shifted onto SDA while SCL is clocked;
    bit order and clock phase are configurable because they are still unknown

A byte is assembled from SDA samples taken when SCL rises; START is SDA falling
while SCL is high, STOP is SDA rising while SCL high.  Whatever comes out is
printed as address/data bytes so it can be compared with the expected I2C traffic
(0x92 = 0x49<<1 for the ISP port, 0xb2 = 0x59<<1 for serial debug).

Usage: ./decode-bits.py /path/to/ftd2xx-shim.log [--msb|--lsb] [--sda bit --scl bit]
"""

import argparse
import re
import sys

WRITE_RE = re.compile(r"FT_Write \((\d+)\): ((?:[0-9a-f]{2} ?)+)")


class Bus:
    def __init__(self, sda_bit, scl_bit, msb_first, verbose):
        self.sda_bit = sda_bit
        self.scl_bit = scl_bit
        self.msb_first = msb_first
        self.verbose = verbose
        self.sda = 1
        self.scl = 1
        self.bits = []
        self.bytes = []
        self.started = False
        self.transactions = []

    def _byte_done(self):
        if len(self.bits) < 9:
            return
        bits, self.bits = self.bits[:9], []
        data = bits[:8]
        if self.msb_first:
            val = 0
            for b in data:
                val = (val << 1) | b
        else:
            val = 0
            for i, b in enumerate(data):
                val |= b << i
        self.bytes.append(val)
        if self.verbose:
            print("      byte %02x ack=%d" % (val, bits[8]))

    def set_lines(self, sda, scl):
        prev_sda, prev_scl = self.sda, self.scl
        # START / STOP are SDA edges while SCL is high
        if prev_scl and scl and prev_sda != sda:
            if not sda:
                if self.started:
                    self.transactions.append(self.bytes)
                self.started = True
                self.bytes = []
                self.bits = []
                if self.verbose:
                    print("    START")
            else:
                if self.started:
                    self.transactions.append(self.bytes)
                    if self.verbose:
                        print("    STOP  %s" %
                              " ".join("%02x" % b for b in self.bytes))
                self.started = False
                self.bytes = []
                self.bits = []
        # data sampled on the rising edge of SCL
        if not prev_scl and scl and self.started:
            self.bits.append(sda)
            if len(self.bits) == 9:
                self._byte_done()
        self.sda, self.scl = sda, scl

    def clock_bit(self, bit):
        """One SCL cycle with SDA held at `bit`."""
        self.set_lines(bit, 0)
        self.set_lines(bit, 1)
        self.set_lines(bit, 0)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("log")
    ap.add_argument("--sda", type=int, default=1)
    ap.add_argument("--scl", type=int, default=0)
    ap.add_argument("--lsb", action="store_true")
    ap.add_argument("--verbose", action="store_true")
    ap.add_argument("--limit", type=int, default=6)
    a = ap.parse_args()

    bus = Bus(a.sda, a.scl, not a.lsb, a.verbose)
    shown = 0
    for line in open(a.log, errors="replace"):
        m = WRITE_RE.search(line)
        if not m:
            continue
        payload = bytes.fromhex(m.group(2).replace(" ", ""))
        i = 0
        while i < len(payload):
            if payload[i] == 0x80 and i + 2 < len(payload):
                val = payload[i + 1]
                bus.set_lines((val >> a.sda) & 1, (val >> a.scl) & 1)
                i += 3
            else:
                b = payload[i]
                bits = range(7, -1, -1) if not a.lsb else range(8)
                for k in bits:
                    bus.clock_bit((b >> k) & 1)
                i += 1
        if len(bus.transactions) >= a.limit:
            break

    print("\n== transactions (%d found before stopping)" % len(bus.transactions))
    for t in bus.transactions[:a.limit]:
        if not t:
            continue
        print("  %s" % " ".join("%02x" % x for x in t))


if __name__ == "__main__":
    main()
