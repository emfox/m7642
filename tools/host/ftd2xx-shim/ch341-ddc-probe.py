#!/usr/bin/env python3
"""ch341-ddc-probe.py -- scan a MStar ISP port on an HDMI/VGA DDC bus from Windows
                         (or Linux) using a CH341A adapter.

Why CH341A: on Windows there is no generic way to drive the GPU's DDC lines as a
raw I2C master, but CH341A is a 10-30 CNY USB-I2C bridge whose vendor DLL
(CH341DLLA64.DLL / CH341DLL.DLL) exposes plain I2C transfers and works on any
machine.  Wire it to the HDMI connector:

    CH341A  SDA  -> HDMI pin 16 (DDC data)
    CH341A  SCL  -> HDMI pin 15 (DDC clock)
    CH341A  GND  -> HDMI pin 17 (DDC/CEC ground)

Usage (Windows):
    python ch341-ddc-probe.py                 # scan 0x00..0x7f
    python ch341-ddc-probe.py --edid          # only check 0x50
    python ch341-ddc-probe.py --isp           # if 0x49 answers, send the ISP read opcode

The DLL is looked up next to this script, then in the usual places.  Pass --dll
to point at it explicitly.
"""

import argparse
import ctypes
import os
import sys

MSTAR_ISP_ADDR = 0x49
EDID_ADDR = 0x50

# MStar DDC-ISP opcodes (from flashrom's programmers/mstarddc_spi.c)
ISP_READ = 0x11
ISP_END = 0x12
ISP_RESET = 0x24


def load_dll(path=None):
    names = []
    if path:
        names.append(path)
    names += ["CH341DLLA64.DLL", "CH341DLL.DLL", "CH341DLLA.dll", "CH341DLL.dll"]
    for n in names:
        try:
            return ctypes.CDLL(n), n
        except OSError:
            continue
    return None, None


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--dll", default=None, help="path to CH341DLLA64.DLL")
    ap.add_argument("--index", type=int, default=0, help="device index (default 0)")
    ap.add_argument("--edid", action="store_true", help="only probe 0x50")
    ap.add_argument("--isp", action="store_true",
                    help="if 0x49 answers, try the ISP read opcode too")
    a = ap.parse_args()

    dll, name = load_dll(a.dll)
    if not dll:
        sys.exit("CH341 DLL not found; install the CH341 driver or pass --dll")
    print("using %s" % name)

    dll.CH341OpenDevice.restype = ctypes.c_void_p
    h = dll.CH341OpenDevice(ctypes.c_ulong(a.index))
    if not h:
        sys.exit("CH341OpenDevice(%d) failed (adapter not plugged?)" % a.index)
    # 0x01 = I2C
    if not dll.CH341SetStream(ctypes.c_ulong(a.index), ctypes.c_ulong(0x01)):
        dll.CH341CloseDevice(ctypes.c_ulong(a.index))
        sys.exit("CH341SetStream(I2C) failed")

    def xfer(write_bytes, read_len=0):
        wbuf = (ctypes.c_uint8 * len(write_bytes))(*write_bytes)
        rbuf = (ctypes.c_uint8 * max(1, read_len))()
        ok = dll.CH341StreamI2C(ctypes.c_ulong(a.index),
                                ctypes.c_ulong(len(write_bytes)), wbuf,
                                ctypes.c_ulong(read_len), rbuf)
        return bool(ok), bytes(bytearray(rbuf[:read_len]))

    addrs = [EDID_ADDR] if a.edid else list(range(0x03, 0x78))
    found = []
    for adr in addrs:
        ok, _ = xfer([adr << 1], 0)
        if ok:
            found.append(adr)
            tag = ""
            if adr == EDID_ADDR:
                tag = " (EDID)"
            elif adr == MSTAR_ISP_ADDR:
                tag = " (MStar ISP?)"
            print("  0x%02x ACK%s" % (adr, tag))

    if not found:
        print("RESULT: nothing answered -- check wiring / TV powered / right HDMI port")
        dll.CH341CloseDevice(ctypes.c_ulong(a.index))
        return

    if MSTAR_ISP_ADDR in found and a.isp:
        ok, data = xfer([(MSTAR_ISP_ADDR << 1) | 1, ISP_READ], 8)
        print("ISP read opcode: ok=%s data=%s" %
              (ok, data.hex() if ok else "-"))
        if ok and set(data) <= {0xff}:
            print("  all-0xFF: not a MStar ISP session (an ordinary monitor "
                  "does the same)")
        elif ok:
            print("  non-FF data -- this is a real ISP conversation")
        xfer([(MSTAR_ISP_ADDR << 1), ISP_END], 0)

    dll.CH341CloseDevice(ctypes.c_ulong(a.index))


if __name__ == "__main__":
    main()
