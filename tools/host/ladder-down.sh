#!/bin/bash
# ladder-down.sh -- run the documented baseline ladder from the bottom up.
#
# BASELINES.md section 5 says: when something stops working, step *down* the
# ladder and verify the rung you land on, instead of inventing a new mechanism.
# This script does exactly that and nothing else:
#
#   bl1  bare 7.3.5 + dmesg channel, no USB   -> "Run /init as init process"
#   up7  upstream-shaped USB stack            -> 0e8d:7663 enumeration
#   bl2  the old vendor EHCI stack            -> 0e8d:7663 enumeration
#
# The first rung that fails is the finding: if bl1 fails, the problem is the
# "boot our image from the recovery slot" route itself, not any kernel change,
# and no further experiment is allowed until that is fixed.
#
# Each rung is judged only by its documented markers, printed with PASS/FAIL.
set -u
ROOT=$HOME/coding/m7642
OUT=$HOME/coding/m7642-build/out
LOG=$HOME/coding/m7642-build/logs/ladder-$(date +%H%M).log

say(){ echo "[$(date +%T)] $*" | tee -a "$LOG"; }

rung(){
	local tag=$1 dmesg=$OUT/$1-readback.dmesg.txt
	say "== $tag"
	if ! FAST=1 WAIT_S=150 "$ROOT/tools/host/run-image.sh" "$tag" >>"$LOG" 2>&1; then
		say "   $tag: run-image.sh failed (see $LOG)"; return 1
	fi
	grep -q "Run /init as init process" "$dmesg" 2>/dev/null || {
		say "   $tag: FAIL -- no '/init' marker"; return 1; }
	say "   $tag: userspace reached  PASS"
	return 0
}

say "ladder: start"
# The gate first: host tools, source/config drift, archived md5s and the TV-side
# state (partitions, BCB, env).  A rung failing while the gate is red says nothing
# about the kernel.
"$ROOT/tools/host/preflight.sh" | sed 's/^/   /' || { say "ladder: STOP -- preflight failed"; exit 20; }
rung bl1 || { say "ladder: STOP at bl1 -- the boot route itself is broken, no experiments"; exit 10; }
grep -qE "usb 1-1|idVendor=0e8d" "$OUT/bl1-readback.dmesg.txt" 2>/dev/null && \
	say "   bl1: WARNING -- saw USB lines, bl1 was supposed to have none"

rung up7 || { say "ladder: STOP at up7 -- next rung down is bl1 (already passed), so USB is the difference"; exit 11; }
grep -q "idVendor=0e8d, idProduct=7663" "$OUT/up7-readback.dmesg.txt" 2>/dev/null \
	&& say "   up7: 0e8d:7663 enumerated  PASS" \
	|| { say "   up7: FAIL -- no enumeration"; exit 12; }

say "ladder: both rungs PASS -- the slot route and the USB stack are as documented"
say "ladder: log $LOG"
