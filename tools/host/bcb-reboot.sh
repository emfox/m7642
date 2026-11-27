#!/bin/bash
# bcb-reboot.sh -- set the BCB to "boot-recovery" and reboot *without* going
# through Android's shutdown path.
#
# Why: on 2026-11-27 a freshly flashed recovery image stopped coming up at all,
# and the one thing that had changed on the box was a factory rescue flash.  If
# something inside Android rewrites the recovery partition on shutdown (the old
# notes already say Android restores the factory image there), then the window
# between `dd` and `adb reboot recovery` is enough to lose the image -- and what
# boots is the factory recovery, which ignores the remote and starts no adb.
#
# Writing the BCB ourselves and bouncing the kernel with sysrq-b skips that
# shutdown path entirely: nothing of Android gets a chance to run.
set -u
TVSH=/home/emfox/coding/m7642/tools/host/tvsh.sh

$TVSH 'getprop sys.boot_completed' >/dev/null 2>&1 || { echo "bcb-reboot: Android not reachable" >&2; exit 1; }

# struct bootloader_message: command[32] status[32] recovery[768] ...
# "boot-recovery" in command[] is what makes mboot run recoverycmd.
$TVSH '/vendor/bin/busybox dd if=/dev/zero of=/dev/block/by-name/misc bs=1 count=32 conv=notrunc 2>/dev/null; \
       printf boot-recovery | /vendor/bin/busybox dd of=/dev/block/by-name/misc bs=1 count=13 conv=notrunc 2>/dev/null; \
       /vendor/bin/busybox sync'

CMD=$($TVSH '/vendor/bin/busybox dd if=/dev/block/by-name/misc bs=13 count=1 2>/dev/null | /vendor/bin/busybox od -v -A n -c | tr -d " \n"')
case "$CMD" in
*boot-recovery*) ;;
*) echo "bcb-reboot: BCB write did not stick: [$CMD]" >&2; exit 1 ;;
esac
echo "bcb-reboot: BCB set, bouncing the kernel with sysrq-b"

# sysrq-b: emergency restart, no device_shutdown, no Android hooks.
$TVSH 'echo b > /proc/sysrq-trigger' >/dev/null 2>&1 || true
