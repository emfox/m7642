#!/bin/bash
# and-inject.sh -- run a freestanding probe inside an Android process.
#
# Why injection is the only way left (measured 2026-12-06):
#   * a fresh mmap of /dev/miomap from our own process rebooted the box 3 times
#     (twice with MAP_FIXED, once with the vendor's offset convention);
#   * /proc/<pid>/mem and PTRACE_PEEKDATA return EIO for those mappings, from a
#     64-bit and a 32-bit tracer alike -- they are VM_IO/VM_PFNMAP, which the
#     kernel refuses to read from outside the owning process.
# So the RIU can only be read from inside a process that already owns a mapping.
#
# usage: and-inject.sh <probe.so> [remote-name]
#   pushes libutopia.so if the device does not have it, pushes the probe, and
#   runs it with LD_PRELOAD in one adb invocation (files pushed to
#   /data/local/tmp have a habit of vanishing between invocations).
set -u
ROOT=$HOME/coding/m7642
ADB=${ADB:-/usr/bin/adb}
TV=${TV:-192.168.10.61:5555}
PROBE=$1
NAME=${2:-$(basename "$1")}
LIB=$HOME/coding/m7642-build/tmp/android-libs/libutopia.so
[ -f "$PROBE" ] || { echo "no such probe: $PROBE"; exit 1; }

conn() { $ADB kill-server >/dev/null 2>&1; $ADB start-server >/dev/null 2>&1; \
         $ADB connect "$TV" >/dev/null 2>&1; sleep 2; }

conn
UP=$($ADB -s "$TV" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')
[ "$UP" = 1 ] || { echo "device is not Android (boot_completed='$UP')"; exit 1; }

# libutopia.so must be on the device: the probe dlopens it by that exact path.
HAVE=$($ADB -s "$TV" shell 'ls -l /data/local/tmp/libutopia.so 2>/dev/null' | tr -d '\r' | awk '{print $5}')
WANT=$(stat -c %s "$LIB")
if [ "$HAVE" != "$WANT" ]; then
	echo "== pushing libutopia.so ($WANT bytes) -- takes a moment"
	$ADB -s "$TV" push "$LIB" /data/local/tmp/libutopia.so >/dev/null 2>&1 || {
		echo "push libutopia failed"; exit 1; }
fi

echo "== pushing probe $PROBE"
$ADB -s "$TV" push "$PROBE" "/data/local/tmp/$NAME" >/dev/null 2>&1 || {
	echo "push probe failed"; exit 1; }

echo "== running (probe output follows; a silent return usually means the box rebooted)"
timeout 40 $ADB -s "$TV" shell \
	"chmod 755 /data/local/tmp/$NAME; su -c 'LD_PRELOAD=/data/local/tmp/$NAME /system/bin/sh -c :' 2>&1" \
	| tr -d '\r'

conn
AFTER=$($ADB -s "$TV" shell cat /proc/uptime 2>/dev/null | tr -d '\r' | awk '{print int($1)}')
echo "== uptime after run: ${AFTER:-unreachable}s"
