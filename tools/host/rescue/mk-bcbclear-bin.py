#!/usr/bin/env python3
"""Build a *script-only* MStar upgrade BIN whose script clears the sticky BCB.

Why this is needed
------------------
`adb reboot recovery` leaves "boot-recovery" in the `misc` partition.  Our
normal loop never clears it, because the hand-over is done by the panic
trampoline (a jump into the vendor kernel) and mboot never runs again.  The
moment the box does a real cold boot after that -- standby, power cut, a
watchdog reset -- mboot reads the stale BCB, boots the *recovery* slot, and
stays there: the factory recovery ignores the IR remote and brings up no adb,
so there is no way back in over the network.  That is how the box was stranded
on 2026-11-27.

This BIN contains no payload at all: it is 16 KiB of MBOOT script plus the
32-byte footer, so the script runs and `mmc erase.p misc` wipes the BCB.  Put
it on a FAT32 stick as MstarUpgrade.bin in the root directory, plug the stick
into the TV, and power the TV on: mboot runs it, clears `misc`, and (per
recovery-stick.md) ignores a BIN it does not like without touching flash, so
the attempt is safe either way.

Use tools/host/clear-bcb.sh instead when Android is reachable -- that one needs
no stick.

Usage: mk-bcbclear-bin.py [-o out.bin]
"""
import argparse
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import mkbin  # noqa: E402  (same directory, vendored helper)


def main():
	ap = argparse.ArgumentParser(description=__doc__,
				     formatter_class=argparse.RawDescriptionHelpFormatter)
	ap.add_argument("-o", "--out", default="MstarUpgrade.bin")
	a = ap.parse_args()

	lines = [
		"#-------------USB Upgrade Bin Info----------------",
		"# Device : tcl_m7642",
		"# Build PATH : clear the sticky boot-recovery flag in misc",
		"",
		"mmc erase.p misc",
		"",
	]
	n = mkbin.build(lines, [], a.out)
	print("wrote %s (%d bytes)" % (a.out, n))
	print("copy it to a FAT32 stick as MstarUpgrade.bin, plug it in, power on")


if __name__ == "__main__":
	main()
