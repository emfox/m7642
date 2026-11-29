#!/bin/bash
# peek-pa.sh -- read a physical address from DRAM *after* our kernel crashed.
#
# Why this exists: when the macb spike hangs the SoC (a bus lockup, so not even
# the watchdog fires), the box has to be power-cycled and our own /init never runs
# again -- which means the only witness left is DRAM itself.  The vendor kernel
# ships a probeRW module on /data/local/tmp that can dump arbitrary physical
# memory from Android, so boot Android, then:
#
#   tools/host/peek-pa.sh 0x2308f000 0x40        # macb stage breadcrumb page
#   tools/host/peek-pa.sh 0x23081000 0x60        # /init report page
#
# Requires: box in Android, adb reachable, root (su), /data/local/tmp/probeRW.ko.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
ADB=$ROOT/tools/tv/adb/platform-tools/adb
TV=${TV:-192.168.10.60:5555}
PA=${1:?usage: peek-pa.sh <phys-addr> [len]}
LEN=${2:-0x40}

sh_() { timeout 60 "$ADB" -s "$TV" shell "su -c '$1'" </dev/null 2>&1 | tr -d '\r'; }

for i in 1 2 3 4 5; do
	"$ADB" connect "$TV" >/dev/null 2>&1
	[ "$("$ADB" devices 2>/dev/null | awk -v t="$TV" '$1==t && $2=="device"{print "y"}')" = y ] && break
	sleep 2
done
if ! "$ADB" devices 2>/dev/null | awk -v t="$TV" '$1==t && $2=="device"{found=1} END{exit !found}'; then
	echo "peek-pa: adb device $TV not reachable" >&2
	exit 1
fi

sh_ "rmmod probeRW" >/dev/null 2>&1
# Keep the rm and the insmod in separate su sessions: done together the module
# sometimes writes before the removal lands and the reader sees a stale file.
sh_ "rm -f /data/local/tmp/probeRW.out" >/dev/null 2>&1
sh_ "insmod /data/local/tmp/probeRW.ko addr=$PA len=$LEN op=r" >/dev/null 2>&1
sleep 2
sh_ "cat /data/local/tmp/probeRW.out" 2>&1 | head -12
sh_ "rmmod probeRW" >/dev/null 2>&1
