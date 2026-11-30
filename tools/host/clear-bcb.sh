#!/bin/bash
# clear-bcb.sh -- wipe the stale "boot-recovery" flag from the misc partition
#
# Why: `adb reboot recovery` writes "boot-recovery" into misc.  Our loop ends by
# handing over to the vendor kernel through the panic trampoline, so mboot never
# runs again and the flag is never cleared.  The next *real* cold boot (standby,
# power cut, watchdog reset) then boots the recovery slot instead of Android --
# and if Android has meanwhile restored the factory recovery image there (it
# does, see RULES section 2), the box ends up in a recovery UI that ignores the
# IR remote and starts no adb.  That is a brick that only a rescue stick fixes.
#
# Run this after every round that reached Android.  run-image.sh does it for
# you; this is the manual entry point.
set -u
ADB=/home/emfox/coding/m7642/tools/tv/adb/platform-tools/adb
TV=${TV:-192.168.10.61:5555}
TVSH=/home/emfox/coding/m7642/tools/host/tvsh.sh

$TVSH 'getprop sys.boot_completed' >/dev/null 2>&1 || { echo "clear-bcb: Android not reachable" >&2; exit 1; }

# The BCB is struct bootloader_message: command[32] status[32] recovery[768] ...
# Zeroing the first 32 bytes means "no command", which boots Android.
$TVSH '/vendor/bin/busybox dd if=/dev/zero of=/dev/block/by-name/misc bs=1 count=32 conv=notrunc 2>&1 | tail -1; /vendor/bin/busybox sync'

OUT=$($TVSH '/vendor/bin/busybox dd if=/dev/block/by-name/misc bs=32 count=1 2>/dev/null | /vendor/bin/busybox od -v -A n -t x1 | tr -d " \n"')
case "$OUT" in
0000000000000000000000000000000000000000000000000000000000000000)
	echo "clear-bcb: misc command field is now zero -- next cold boot goes to Android" ;;
*)
	echo "clear-bcb: WARNING command field is not zero: $OUT" >&2
	exit 1 ;;
esac
