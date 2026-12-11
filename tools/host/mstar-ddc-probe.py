#!/usr/bin/env python3
"""mstar-ddc-probe.py -- look for a MStar ISP port on a DDC (HDMI/VGA) i2c bus.

Why: MStar/MTK TV SoCs expose an in-system-programming port on the DDC i2c bus of
their HDMI/VGA inputs, normally at 7-bit address 0x49 (the vendor tool's
"ISP Slave Address 0x92" is the same address in 8-bit form).  Before spending
money on tools or opening a set, this answers one question: does that port
answer at all?

It only ever does *reads* and one benign mode query, never writes to flash.

Usage:
    ./mstar-ddc-probe.py                 # scan every i2c bus that exists
    ./mstar-ddc-probe.py --bus 18        # only /dev/i2c-18
    ./mstar-ddc-probe.py --list          # just show the adapters

Needs: Linux with i2c-dev (CONFIG_I2C_CHARDEV), python3, and permission on
/dev/i2c-* (run as root or add yourself to the i2c group).
"""

import argparse
import ctypes
import glob
import os
import struct
import sys
import time

I2C_RDWR = 0x0707
I2C_SMBUS = 0x0720
SMBUS_QUICK = 0

I2C_SLAVE = 0x0703
MSTAR_ISP_ADDR = 0x49   # 7-bit; vendor tools call it 0x92 (8-bit)
EDID_ADDR = 0x50
DDC_CI_ADDR = 0x37

# MStar DDC-ISP command bytes, from flashrom's programmers/mstarddc_spi.c
MSTARDDC_SPI_WRITE = 0x10
MSTARDDC_SPI_READ = 0x11
MSTARDDC_SPI_END = 0x12
MSTARDDC_SPI_RESET = 0x24


class i2c_msg(ctypes.Structure):
    _fields_ = [("addr", ctypes.c_uint16),
                ("flags", ctypes.c_uint16),
                ("len", ctypes.c_uint16),
                ("buf", ctypes.POINTER(ctypes.c_uint8))]


class i2c_rdwr_ioctl_data(ctypes.Structure):
    _fields_ = [("msgs", ctypes.POINTER(i2c_msg)),
                ("nmsgs", ctypes.c_uint32)]


def _msgs(list_of_msgs):
    """list_of_msgs: [(addr, is_read, bytes)] -> (ioctl_data, keepalive)."""
    n = len(list_of_msgs)
    arr = (i2c_msg * n)()
    keep = []
    for i, (addr, is_read, data) in enumerate(list_of_msgs):
        buf = (ctypes.c_uint8 * max(1, len(data)))()
        for j, b in enumerate(data):
            buf[j] = b
        arr[i].addr = addr
        arr[i].flags = 1 if is_read else 0
        arr[i].len = len(data)
        arr[i].buf = buf
        keep.append(buf)
    data = i2c_rdwr_ioctl_data(arr, n)
    return data, keep


def transfer(fd, list_of_msgs):
    data, keep = _msgs(list_of_msgs)
    ctypes.set_errno(0)
    if ctypes.CDLL(None, use_errno=True).ioctl(fd, I2C_RDWR,
                                               ctypes.byref(data)) < 0:
        err = ctypes.get_errno()
        raise OSError(err, os.strerror(err))
    return keep


def bus_name(path):
    try:
        with open(os.path.join("/sys/class/i2c-dev", os.path.basename(path),
                               "name")) as f:
            return f.read().strip()
    except OSError:
        return "?"


class smbus_data(ctypes.Structure):
    _fields_ = [("block", ctypes.c_uint8 * 34)]


class smbus_ioctl_data(ctypes.Structure):
    _fields_ = [("read_write", ctypes.c_uint8),
                ("command", ctypes.c_uint8),
                ("size", ctypes.c_uint32),
                ("data", ctypes.POINTER(smbus_data))]


def probe_addr(fd, addr):
    """True if the address is acknowledged (SMBus quick write, like i2cdetect).

    SMBUS_QUICK sends only the address phase, so an absent device NAKs and the
    ioctl fails.  A plain i2c read is not a reliable probe: several GPU
    adapters report success even when nothing answered.
    """
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.ioctl(fd, I2C_SLAVE, ctypes.c_ulong(addr)) < 0:
        return False
    arg = smbus_ioctl_data()
    arg.read_write = 0          # write
    arg.command = 0
    arg.size = SMBUS_QUICK
    arg.data = ctypes.POINTER(smbus_data)()   # NULL: SMBUS_QUICK needs no data
    ctypes.set_errno(0)
    if libc.ioctl(fd, I2C_SMBUS, ctypes.byref(arg)) < 0:
        return False
    return True


def read_edid(fd):
    """Standard EDID read: write the offset 0, then read the 8-byte header."""
    try:
        keep = transfer(fd, [(EDID_ADDR, False, b"\x00"),
                             (EDID_ADDR, True, b"\x00" * 8)])
        return bytes(bytearray(keep[1][:8]))
    except OSError:
        return None


def try_isp_query(fd):
    """Send the benign 'read' opcode and see whether anything comes back."""
    out = {}
    try:
        transfer(fd, [(MSTAR_ISP_ADDR, False, bytes([MSTARDDC_SPI_READ]))])
        keep = transfer(fd, [(MSTAR_ISP_ADDR, True, b"\x00" * 8)])
        out["read"] = bytes(bytearray(keep[0][:8])).hex()
    except OSError as e:
        out["read"] = "ERR %s" % e
    try:
        transfer(fd, [(MSTAR_ISP_ADDR, False, bytes([MSTARDDC_SPI_END]))])
        out["end"] = "ok"
    except OSError as e:
        out["end"] = "ERR %s" % e
    return out


def scan_bus(path, do_query, quiet=False):
    if not quiet:
        print("== %s (%s)" % (path, bus_name(path)))
    try:
        fd = os.open(path, os.O_RDWR)
    except OSError as e:
        print("   cannot open: %s" % e)
        return None
    try:
        edid = read_edid(fd)
        edid_ok = bool(edid and edid[:8] == bytes.fromhex("00ffffffffffff00"))
        if edid_ok:
            if not quiet: print("   0x50 responds, EDID header ok -> this is a DDC bus with a sink")
        elif edid and not quiet:
            if not quiet: print("   0x50 responds but the EDID header looks odd: %s" % edid.hex())
        elif not quiet:
            print("   0x50 does not respond (no DDC sink on this bus)")

        have_isp = probe_addr(fd, MSTAR_ISP_ADDR)
        have_ddcci = probe_addr(fd, DDC_CI_ADDR)
        if not quiet: print("   0x49 (MStar ISP): %s" % ("ANSWERS" if have_isp else "no answer"))
        if not quiet: print("   0x37 (DDC/CI)   : %s" % ("present" if have_ddcci else "absent"))
        verdict = None
        if have_isp and do_query:
            r = try_isp_query(fd)
            if not quiet: print("   ISP query: %s" % r)
            data = r.get("read", "")
            if data.startswith("ERR"):
                verdict = "answers but rejects the ISP opcodes"
            elif set(data) <= {"f"}:
                verdict = ("answers but returns all-0xFF: this is not a MStar ISP "
                           "session (a plain monitor does exactly this)")
            else:
                verdict = "returned data for the ISP opcode -- worth pursuing"
            if not quiet:
                print("   verdict: %s" % verdict)
        if quiet:
            print("   %-12s EDID=%-3s 0x49=%-3s%s" % (
                path, "ok" if edid_ok else "no", "yes" if have_isp else "no",
                ("  -> " + verdict) if verdict else ""))
        return verdict
    finally:
        os.close(fd)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--bus", type=int, action="append",
                    help="only this bus number (may be repeated)")
    ap.add_argument("--list", action="store_true", help="list adapters and stop")
    ap.add_argument("--no-query", action="store_true",
                    help="do not send the ISP read opcode, only probe addresses")
    ap.add_argument("--repeat", type=int, default=1, metavar="N",
                    help="scan N times (default 1); use with power-cycling to "
                         "catch an ISP window that only opens early in boot")
    ap.add_argument("--interval", type=float, default=0.5, metavar="S",
                    help="seconds between scans with --repeat (default 0.5)")
    a = ap.parse_args()

    buses = sorted(glob.glob("/dev/i2c-*"), key=lambda p: int(p.rsplit("-", 1)[1]))
    if a.bus:
        buses = ["/dev/i2c-%d" % b for b in a.bus]
    if not buses:
        sys.exit("no /dev/i2c-* found; load i2c-dev (modprobe i2c-dev)")

    if a.list:
        for p in buses:
            print("%-14s %s" % (p, bus_name(p)))
        return

    hits = []
    quiet = a.repeat > 1
    for n in range(a.repeat):
        if quiet:
            print("--- pass %d/%d" % (n + 1, a.repeat))
        for p in buses:
            if not os.path.exists(p):
                if not quiet:
                    print("== %s missing" % p)
                continue
            v = scan_bus(p, not a.no_query, quiet=quiet)
            if v:
                hits = [(q, w) for q, w in hits if q != p]
                hits.append((p, v))
                if "worth pursuing" in v:
                    break
        if hits and any("worth pursuing" in v for _, v in hits):
            print("stopping early: an ISP opcode returned real data")
            break
        if n + 1 < a.repeat:
            time.sleep(a.interval)

    print()
    if hits:
        for p, v in hits:
            print("RESULT on %s: %s" % (p, v))
        print()
        print("Note: on a plain monitor 0x49 also answers (some chip on the same")
        print("bus) but the ISP opcodes return all-0xFF.  Only a non-FF response")
        print("means a real MStar ISP session.  Absence of 0x49, however, is a")
        print("definitive no.")
    else:
        print("RESULT: no 0x49 anywhere -> the SoC's ISP port is not on this bus.")
        print("        If a bus showed a working EDID above, DDC itself is fine and")
        print("        the ISP port simply is not exposed; over HDMI/VGA this route")
        print("        is then closed for this set.")


if __name__ == "__main__":
    main()
