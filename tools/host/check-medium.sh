#!/bin/bash
# check-medium.sh -- does a write to the eMMC actually reach the medium?
#
# Why: on 2026-11-27 the mboot environment was rewritten from Android, read back
# correctly, and then came back with the *old* contents after a power cycle --
# and mboot does not touch the U-disk (or the environment) unless the set's power
# button is held at power-on.  The simplest explanation is that the writes only
# landed in the page cache: every read-back through the block device would then
# confirm a write that the medium never saw.
#
# That matters far beyond the environment.  run-image.sh verifies the recovery
# slot by reading it back through the same block device; if writes do not stick,
# that check passes while mboot keeps loading the factory image -- which is
# exactly the "no dump, no adb, constant 77 W" every image showed after the
# factory rescue.
#
# Method: write a recognisable pattern into a scratch area of the *cache*
# partition (nothing uses it while Android idles), sync, drop the page cache, and
# read it back.  Repeated three times: one failure is a cache artefact, three
# failures mean writes are not reaching the medium.
#
#	check-medium.sh [--partition cache|recovery]
set -u
ROOT=$HOME/coding/m7642
ADB=$ROOT/tools/tv/adb/platform-tools/adb
TV=192.168.10.60:5555
PART=${1:-cache}
PAT='M7642-MEDIUM-TEST'
OFF=0x200000        # 2 MiB into the partition, well clear of anything in use

sh_(){ timeout 60 $ADB -s $TV exec-out "su -c '$1'" </dev/null 2>&1 | tr -d '\r'; }

timeout 10 $ADB connect $TV >/dev/null 2>&1
[ "$(sh_ 'getprop sys.boot_completed' | tail -1)" = "1" ] || { echo "check-medium: Android not reachable"; exit 1; }

echo "== target partition: $PART @ +$OFF"
sh_ "ls -l /dev/block/by-name/$PART" | tail -1

fail=0
for i in 1 2 3; do
	printf '%-28s %s\n' "round $i: write" "$(sh_ "printf '$PAT-$i' | /vendor/bin/busybox dd of=/dev/block/by-name/$PART bs=1 seek=$OFF conv=notrunc 2>&1 | tail -1")"
	sh_ '/vendor/bin/busybox sync'
	# Push the page cache out so the next read has to come from the medium.
	sh_ 'sync; echo 3 > /proc/sys/vm/drop_caches'
	sleep 1
	got=$(sh_ "/vendor/bin/busybox dd if=/dev/block/by-name/$PART bs=20 skip=$((OFF/1)) count=1 2>/dev/null | /vendor/bin/busybox strings | head -1")
	printf '%-28s [%s]\n' "round $i: read back" "$got"
	case "$got" in
	*"$PAT-$i"*) ;;
	*) fail=$((fail+1)) ;;
	esac
done

if [ $fail -eq 0 ]; then
	echo "== VERDICT: writes reach the medium (3/3 survived a cache drop)"
	echo "   => the slot really is updated; the failure is on the boot/hand-over side"
	exit 0
fi
echo "== VERDICT: $fail/3 writes did NOT survive the cache drop"
echo "   => writes are not reaching the eMMC (page cache only).  Every 'slot"
echo "      verified' message in run-image.sh is therefore worthless, and mboot has"
echo "      been loading the factory image all along."
exit 10
