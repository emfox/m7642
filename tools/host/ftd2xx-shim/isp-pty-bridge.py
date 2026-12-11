#!/usr/bin/env python3
"""isp-pty-bridge.py -- put a pty in front of ISP_Tool's "COM" mode and decode
                        the bit-banged I2C it writes into real I2C transactions.

Why: ISP_Tool does not talk to an FTDI board by default.  Its own settings file
(isp_tool.json) shows it drives the I2C lines by writing a port register --
"Port Index(0-1:LPT, 2-9:COM)", "Port Base Address" 888 (0x378), and pin
numbers for SDA_OUT/SDA_IN/SCL_OUT/SCL_IN.  On Wine the LPT path dies on a
privileged 'out' instruction, but the COM path only writes bytes to a file, so a
pty can stand in for the port.

Usage:
    ./isp-pty-bridge.py --link /tmp/isp-com1            # decode + log only
    ./isp-pty-bridge.py --link /tmp/isp-com1 --bus 18   # also drive /dev/i2c-18

Then point Wine at it:
    ln -sf /tmp/isp-com1 ~/.wine/dosdevices/com1

The pin mapping is taken from the tool's own settings:
    SDA_OUT 8, SDA_IN 10, SCL_OUT 16, SCL_IN 14
which look like a 24-bit port space (data 0-7, status 8-15, control 16-23), so
by default bit(8 & 7) = bit0 of the byte is SDA and bit(16 & 7) = bit0 ... that
cannot be right for both, so the mapping is configurable and, until it is
confirmed against a real capture, the bridge logs every byte with its bits
decoded and reports what it thinks the I2C lines are doing.

Everything is logged to --log (default /tmp/isp-pty.log) as
    RX <hex>   SDA=<0|1> SCL=<0|1>
so a capture can be turned into a correct mapping afterwards.
"""

import argparse
import os
import pty
import select
import signal
import sys
import time
import tty

MSTAR_ISP_ADDR = 0x49


def now():
    return time.strftime("%H:%M:%S")


class I2CDecoder:
    """Reassemble I2C from (sda, scl) samples using a start/bit/stop state machine."""

    def __init__(self, bus=None, addr=MSTAR_ISP_ADDR):
        self.bus = bus
        self.addr = addr
        self.prev_scl = 1
        self.prev_sda = 1
        self.started = False
        self.bits = []
        self.bytes = []
        self.writes = 0

    def sample(self, sda, scl, log):
        # start: SDA falls while SCL is high
        if self.prev_scl and self.prev_sda and not sda:
            self.started = True
            self.bits = []
            self.bytes = []
            log("  START")
        # stop: SDA rises while SCL is high
        elif self.prev_scl and not self.prev_sda and sda:
            if self.started:
                log("  STOP (%d byte(s): %s)" %
                    (len(self.bytes), " ".join("%02x" % b for b in self.bytes)))
                self.emit(log)
            self.started = False
            self.bits = []
            self.bytes = []
        # data bit sampled on the rising edge of SCL
        elif not self.prev_scl and scl and self.started:
            self.bits.append(1 if sda else 0)
            if len(self.bits) == 9:
                val = 0
                for i in range(8):
                    val = (val << 1) | self.bits[i]
                ack = self.bits[8]
                self.bytes.append(val)
                log("  byte %02x ack=%d" % (val, ack))
                self.bits = []
        self.prev_scl = scl
        self.prev_sda = sda

    def emit(self, log):
        """Replay the captured byte sequence as one I2C write, if asked to."""
        if not self.bus or not self.bytes:
            return
        import ctypes
        import fcntl
        import struct

        class i2c_msg(ctypes.Structure):
            _fields_ = [("addr", ctypes.c_uint16), ("flags", ctypes.c_uint16),
                        ("len", ctypes.c_uint16),
                        ("buf", ctypes.POINTER(ctypes.c_uint8))]

        class i2c_rdwr(ctypes.Structure):
            _fields_ = [("msgs", ctypes.POINTER(i2c_msg)),
                        ("nmsgs", ctypes.c_uint32)]

        data = bytes(self.bytes)
        fd = os.open(self.bus, os.O_RDWR)
        try:
            buf = (ctypes.c_uint8 * len(data))(*data)
            m = i2c_msg()
            m.addr = self.addr
            m.flags = 0
            m.len = len(data)
            m.buf = buf
            d = i2c_rdwr(ctypes.pointer(m), 1)
            try:
                fcntl.ioctl(fd, 0x0707, d)
                log("  -> i2c write %s ok" % data.hex())
            except OSError as e:
                log("  -> i2c write %s failed: %s" % (data.hex(), e))
        finally:
            os.close(fd)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--link", default="/tmp/isp-com1",
                    help="symlink path Wine's com1 will point at")
    ap.add_argument("--bus", default=None,
                    help="also replay captured writes to this i2c bus, e.g. /dev/i2c-18")
    ap.add_argument("--log", default="/tmp/isp-pty.log")
    ap.add_argument("--sda-bit", type=int, default=0,
                    help="bit index of SDA inside the written byte (default 0)")
    ap.add_argument("--scl-bit", type=int, default=1,
                    help="bit index of SCL inside the written byte (default 1)")
    a = ap.parse_args()

    master, slave = pty.openpty()
    tty.setraw(master)
    tty.setraw(slave)
    slave_name = os.ttyname(slave)
    try:
        os.unlink(a.link)
    except OSError:
        pass
    os.symlink(slave_name, a.link)

    log_f = open(a.log, "a", buffering=1)
    def log(msg):
        line = "%s %s" % (now(), msg)
        print(line, flush=True)
        log_f.write(line + "\n")

    log("pty %s, link %s, bus %s, sda=bit%d scl=bit%d" %
        (slave_name, a.link, a.bus or "(none)", a.sda_bit, a.scl_bit))

    dec = I2CDecoder(bus=a.bus)
    running = True

    def stop(*_):
        nonlocal running
        running = False

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)

    while running:
        r, _, _ = select.select([master], [], [], 0.5)
        if not r:
            continue
        try:
            data = os.read(master, 256)
        except OSError:
            break
        if not data:
            continue
        for b in data:
            sda = (b >> a.sda_bit) & 1
            scl = (b >> a.scl_bit) & 1
            log("RX %02x  SDA=%d SCL=%d" % (b, sda, scl))
            dec.sample(sda, scl, log)

    log("stopped")
    log_f.close()


if __name__ == "__main__":
    main()
