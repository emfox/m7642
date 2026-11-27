#!/bin/bash
# wifi-round.sh <tag> [--keep-dmesg]
#
# One WiFi experiment round on the fast loop.
#
# Why this exists: the mt76 bulk path hard-hangs the box, and until the watchdog
# was found every such round cost a manual power cycle plus a round of guessing.
# Now /init can arm the MStar watchdog ("m7642_wdt_ms=N", see
# Documentation/mstar/m7642/vendor-wdt-xiu.md), so a hung round recovers by
# itself and the two outcomes are distinguishable by *when* the box comes back:
#
#   +20..30 s, report page has dmesg  -> SURVIVED: the kernel lived to /init's
#                                        deadline, and the log says how far the
#                                        driver got
#   +40..70 s, report page empty      -> HUNG: the watchdog bit and reset the
#                                        chip (DRAM is lost, so there is no log)
#
# The WiFi experiments build in their own tree (kernel/linux-735-wifi) so that
# switching between this and the baseline costs nothing.
set -u
TAG=${1:?usage: wifi-round.sh <tag>}
KEEP=${2:-}
ROOT=$HOME/coding/m7642
LOG=$HOME/coding/m7642-build/logs/round-$TAG.log

{
	$ROOT/tools/host/build-image.sh linux-735-wifi "$TAG" || exit 1
} > "$LOG" 2>&1
tail -2 "$LOG"

OUT=${OUT:-$HOME/coding/m7642-build/out/$TAG-readback}
if FAST=1 WAIT_S=200 "$ROOT/tools/host/run-image.sh" "$TAG" >> "$LOG" 2>&1; then
	:
else
	echo "round: run-image.sh failed, see $LOG"
	tail -5 "$LOG"
	exit 1
fi

RET=$(grep -o 'RETURNED +[0-9]*s' "$LOG" | tail -1)
VERD=$(grep -o 'VERDICT .*' "$LOG" | tail -1)

echo "== $TAG: $RET / $VERD"
case "$VERD" in
*RAN*)
	echo "== SURVIVED -- kernel reached /init (log: $OUT.dmesg.txt)"
	grep -cE "mt76|mt7663|usb 1-1" "$OUT.dmesg.txt" 2>/dev/null |
		sed 's/^/   driver lines in log: /'
	;;
*"no report"*)
	echo "== HUNG -- watchdog reset the box (no DRAM survived, no log)"
	;;
*)
	echo "== unexpected verdict, inspect $LOG"
	;;
esac

[ "$KEEP" = "--keep-dmesg" ] || true
