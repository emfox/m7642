#!/bin/bash
# try-recoverycmd.sh -- bisect mboot's recoverycmd with a KNOWN-GOOD payload.
#
# Why: on 2026-11-27 18:5x the box booted a factory boot.img through
# `recoverycmd = mmc erase.p misc; mmc read.p 0x25000000 boot 0x02000000;
# bootm 0x25000000` in +10 s, but did NOT come back when the *same bytes* sat in
# the recovery partition and were read with
#
#   mmc erase.p misc; mmc read.p 0x23000000 dtb 0x00100000;
#   mmc read.p 0x25000000 recovery 0x02000000; run stagecmd; bootm 0x25000000
#
# Same load address, same length, same payload -- so the fault is in the command
# sequence, not in the image.  This script swaps one recoverycmd into the
# environment (both copies, CRC-verified, source block kept for rollback) and
# then does one verified recovery boot, so each candidate costs one round.
#
#   try-recoverycmd.sh '<recoverycmd string>'
#   try-recoverycmd.sh --restore        # put back the documented self-healing one
#
# The boot itself is instrumented the same way run-image.sh is now:
#   * `adb reboot recovery` must succeed (this ROM's wireless adbd drops, and a
#     swallowed failure used to look exactly like "the image does not boot");
#   * the box must actually go down (ping AND adb both gone) before a return is
#     even looked for.
set -u
ROOT=$HOME/coding/m7642
ADB=$ROOT/tools/tv/adb/platform-tools/adb
TVSH=$ROOT/tools/host/tvsh.sh
TV=192.168.10.61:5555
WAIT=${WAIT:-180}
D=$HOME/coding/m7642-build/logs/try-rc
mkdir -p "$D"

conn(){ timeout 8 $ADB connect $TV >/dev/null 2>&1; }
have(){ [ "$(timeout 6 $ADB -s $TV shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; }

if [ "${1:-}" = "--restore" ]; then
	exec "$ROOT/tools/host/set-env-rec.sh"
fi
RC=${1:?usage: try-recoverycmd.sh '<recoverycmd>' | --restore}

echo "== reading MPOOL+0x2E0000"
ok=0
for k in 1 2 3; do
	conn
	timeout 60 $ADB -s $TV exec-out \
		"su -c '/vendor/bin/busybox dd if=/dev/block/by-name/MPOOL bs=4096 skip=736 count=16 2>/dev/null'" \
		> "$D/orig.bin" 2>/dev/null
	[ "$(stat -c %s "$D/orig.bin" 2>/dev/null || echo 0)" = "65536" ] && { ok=1; break; }
done
[ $ok = 1 ] || { echo "ABORT: cannot read the env block"; exit 1; }
cp "$D/orig.bin" "$D/new.bin"
python3 "$ROOT/tools/host/envtool.py" set "$D/new.bin" "recoverycmd=$RC" >/dev/null || exit 1
python3 "$ROOT/tools/host/envtool.py" verify "$D/new.bin" || exit 1
WANT=$(md5sum "$D/new.bin" | cut -d' ' -f1)

echo "== writing both copies"
for skip in 736 752; do
	w=0
	for k in 1 2 3; do
		conn
		timeout 60 $ADB -s $TV push "$D/new.bin" /data/local/tmp/env-try.bin >/dev/null 2>&1
		out=$(timeout 60 $ADB -s $TV exec-out \
			"su -c '/vendor/bin/busybox dd if=/data/local/tmp/env-try.bin of=/dev/block/by-name/MPOOL bs=4096 seek=$skip count=16 conv=notrunc'" 2>&1 | tail -1)
		case "$out" in *copied*) w=1; break;; *) sleep 2;; esac
	done
	[ $w = 1 ] || { echo "ABORT: write seek=$skip failed"; exit 1; }
done
conn; timeout 30 $ADB -s $TV exec-out "su -c '/vendor/bin/busybox sync; sync'" >/dev/null 2>&1
for skip in 736 752; do
	got=$(timeout 40 $TVSH "dd if=/dev/block/by-name/MPOOL bs=4096 skip=$skip count=16 2>/dev/null | md5sum" | awk '{print $1}' | tail -1)
	[ "$got" = "$WANT" ] || { echo "ABORT: readback seek=$skip [$got] != [$WANT]"; exit 1; }
done
echo "   env ok ($WANT), block saved: $D/orig.bin"
echo "   recoverycmd = $RC"

conn
have || { echo "ABORT: Android is not up; recover the box first (power cycle)"; exit 1; }
have || exit 1
echo "== $(date +%T) adb reboot recovery (uptime $(timeout 6 $ADB -s $TV shell 'cut -d. -f1 /proc/uptime' 2>/dev/null | tr -d '\r')s)"
r=0
for k in 1 2 3; do
	conn
	out=$(timeout 20 $ADB -s $TV reboot recovery 2>&1); rc=$?
	if [ $rc -eq 0 ] && ! printf '%s' "$out" | grep -qi error; then r=1; break; fi
	echo "   reboot attempt $k failed (rc=$rc): $out"
	sleep 3
done
[ $r = 1 ] || { echo "ABORT: adb reboot recovery never succeeded -- NO VERDICT"; exit 1; }
down=0
for i in $(seq 1 25); do
	sleep 2
	if ! ping -c1 -W1 192.168.10.60 >/dev/null 2>&1 && ! have; then down=1; echo "   device down +$(( i * 2 ))s"; break; fi
done
[ $down = 1 ] || { echo "ABORT: box never went down -- NO VERDICT"; exit 1; }
T0=$(date +%s)
for i in $(seq 1 $((WAIT / 5))); do
	sleep 5
	T=$(( $(date +%s) - T0 ))
	[ $((i % 4)) -eq 0 ] && conn
	if have; then
		echo "== VERDICT: RETURNED +${T}s  (uptime $(timeout 6 $ADB -s $TV shell 'cut -d. -f1 /proc/uptime' 2>/dev/null | tr -d '\r')s)"
		exit 0
	fi
	[ $T -ge $WAIT ] && { echo "== VERDICT: NO RETURN after ${T}s"; exit 4; }
done
echo "== VERDICT: NO RETURN"
exit 4
