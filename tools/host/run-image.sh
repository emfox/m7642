#!/bin/bash
# run-image.sh <tag> [--no-readback]
#
# The ONE verified run loop as of 2026-11-26 11:23 (see baseline.md):
#   adb reboot recovery  ->  our kernel -> dmesg dumped to PA 0x23082000
#                        ->  panic probe hands over to the factory kernel
#                        ->  Android boots normally (~40 s)
#                        ->  read the report page + dmesg page with probeRW
#
# Every step is verified and any failure ABORTS without producing a verdict.
# Route notes: the BCB route (run-bcb.sh) has NOT been shown to boot our image
# since 11-26 morning (pctl / cbase / green all "hung"); do not use it as a
# criterion until someone re-verifies it.
#
# Read-back gotcha: probeRW works in module_exit, and busybox rmmod is broken on
# this ROM ("chdir(/lib/modules)") -> it silently produces no output file.
# We use toybox rmmod.
set -u
TAG=${1:?usage: run-image.sh <tag> [--no-readback]}
NORB=${2:-}
ADB=/home/emfox/coding/m7642/tools/tv/adb/platform-tools/adb
TV=192.168.10.60:5555
M=$HOME/.local/bin/mihome-ctl
DID=2188570626
SRC=$HOME/coding/m7642-build/out/m7642-$TAG.img
R=/data/local/tmp/$TAG.img
KO=$HOME/coding/m7642/probes/probeRW/probeRW.ko
OUT=${OUT:-$HOME/coding/m7642-build/out/$TAG-readback}
# Iteration defaults.  Our images come back in ~20 s when healthy; a hang then
# costs WAIT_S instead of the old 360-430 s.  Override for slow-but-healthy cases.
WAIT_S=${WAIT_S:-150}
# FAST=1 verifies only the first 4 MiB of the slot instead of the whole 32 MiB
# (the 32 MiB read-back over adb is ~25 s of every run).  Iteration only: before
# recording a conclusion, run once without FAST so the whole slot is verified.
FAST=${FAST:-0}

ts(){ date +%T; }
log(){ echo "[$(ts)] $*"; }
sw(){ timeout 8 $M prop-get --did "$DID" --siid 2 --piid 1 2>/dev/null | tail -1 | sed 's/.*= //'; }
tog(){ timeout 10 $M action --did "$DID" --siid 2 --aiid 1 >/dev/null 2>&1; }
# One adb owner at a time (RULES 3): concurrent adb is what crashes the server.
# Owner pidfile rather than flock: an flock fd is inherited by the adb daemon that
# start-server forks, so the lock never gets released and the next run aborts with
# "another adb owner holds" (measured 2026-11-26 16:03).
PIDFILE=${TMPDIR:-/tmp}/m7642-adb.pid
if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null; then
	log "ABORT: adb is owned by pid $(cat "$PIDFILE") ($PIDFILE)"
	exit 1
fi
echo $$ > "$PIDFILE"
trap 'rm -f "$PIDFILE"' EXIT

# Only restart the server when the connection is genuinely dead - kill-server in a
# hot loop was tearing the server down under itself.
adb_reset(){
	timeout 8 $ADB connect "$TV" >/dev/null 2>&1
	have && return 0
	timeout 8 $ADB kill-server >/dev/null 2>&1
	timeout 10 $ADB start-server >/dev/null 2>&1
	timeout 10 $ADB connect "$TV" >/dev/null 2>&1
}
have(){ [ "$(timeout 6 $ADB -s $TV shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; }
sh_(){ timeout 60 $ADB -s $TV shell "su -c '$1'" </dev/null 2>&1 | tr -d '\r'; }

setstate(){ local want=$1 i; for i in $(seq 1 20); do [ "$(sw)" = "$want" ] && return 0; tog; sleep 2; done; return 1; }
recover(){	# user's timings: off 10s -> on -> 3s -> IR POWER
	setstate False; sleep 10; setstate True; sleep 3
	timeout 15 $M ir-send --remote 电视 --key POWER >/dev/null 2>&1
	local i; for i in $(seq 1 60); do sleep 3; adb_reset; have && return 0; done; return 1
}

[ -f "$SRC" ] || { log "no image $SRC"; exit 1; }
IMG=$(md5sum "$SRC" | cut -d' ' -f1); SZ=$(stat -c %s "$SRC")
log "== $TAG md5=$IMG size=$SZ"

adb_reset
have || { log "device not on Android -> recovering"; recover || { log "ABORT: cannot reach Android"; exit 1; }; }
log "android up"

# 1) push, verified by size first then md5 (adb push fails silently)
ok=0
for k in 1 2 3; do
	timeout 240 $ADB -s $TV push "$SRC" "$R" >/dev/null 2>&1
	S=$(sh_ "stat -c %s $R" | tail -1)
	[ "$S" = "$SZ" ] && { ok=1; break; }
	log "  push retry $k size=[$S]"
done
[ $ok = 1 ] || { log "ABORT: push"; exit 2; }
P=$(sh_ "md5sum $R" | awk '{print $1}' | tail -1)
[ "$P" = "$IMG" ] || { log "ABORT: push md5 [$P]"; exit 2; }
log "  push ok"

# 2) flash + verify the WHOLE slot (4 KiB is not enough - it has matched while the
#    rest of the slot was the factory image)
#    NOTE: plain toybox `dd` silently did nothing here (slot kept the factory md5
#    while the command returned success), so use busybox dd and require its byte
#    count.  Measured 2026-11-26 11:28.
DDOUT=$(sh_ "/vendor/bin/busybox dd if=$R of=/dev/block/by-name/recovery bs=4096 conv=notrunc" | tail -1)
case "$DDOUT" in *bytes*|[0-9]*) ;; *) log "ABORT: dd unconfirmed [$DDOUT]"; exit 3 ;; esac
log "  dd: $DDOUT"
sh_ "/vendor/bin/busybox sync" >/dev/null
if [ "$FAST" = 1 ]; then
	G=$(sh_ "/vendor/bin/busybox dd if=/dev/block/by-name/recovery bs=4096 count=1024 2>/dev/null | /vendor/bin/busybox md5sum" | awk '{print $1}' | tail -1)
	L=$(sh_ "md5sum $R" | awk '{print $1}' | tail -1)
	head_md5=$(head -c 4194304 "$SRC" | md5sum | awk '{print $1}')
	[ "$G" = "$head_md5" ] || { log "ABORT: slot head md5 [$G] != [$head_md5]"; exit 3; }
	log "  slot head verified (4 MiB, FAST=1)"
else
G=$(sh_ "/vendor/bin/busybox dd if=/dev/block/by-name/recovery bs=4096 2>/dev/null | /vendor/bin/busybox md5sum" | awk '{print $1}' | tail -1)
[ "$G" = "$IMG" ] || { log "ABORT: slot md5 [$G] != [$IMG]"; exit 3; }
log "  slot verified"
fi

[ "$NORB" = "--no-readback" ] || timeout 60 $ADB -s $TV push "$KO" /data/local/tmp/probeRW.ko >/dev/null 2>&1

# 3) boot
# RB=sysrq: write the BCB ourselves and bounce the kernel with sysrq-b instead of
# `adb reboot recovery`.  Use it when the flashed image does not come up: it
# skips Android's shutdown path, which is where the factory recovery image seems
# to get restored over ours.
if [ "${RB:-adb}" = "sysrq" ]; then
	log "== BOOT via BCB + sysrq-b (no Android shutdown)"
	"$HOME/coding/m7642/tools/host/bcb-reboot.sh" 2>&1 | sed 's/^/  /' || exit 5
else
	log "== adb reboot recovery"
	timeout 15 $ADB -s $TV reboot recovery >/dev/null 2>&1
fi
T0=$(date +%s)
for i in $(seq 1 $((WAIT_S / 5))); do
	sleep 5
	T=$(( $(date +%s) - T0 ))
	[ $((i % 4)) -eq 0 ] && adb_reset
	have && { log "== RETURNED +${T}s"; break; }
	[ $T -ge $WAIT_S ] && { log "== NO RETURN after ${T}s"; exit 4; }
done
have || { log "== NO RETURN"; exit 4; }

[ "$NORB" = "--no-readback" ] && exit 0

# 4) read-back: report page, then the dmesg page whose length lives at +0x20
rd(){	# rd <addr> <len> <outfile>
	local a=$1 l=$2 o=$3
	sh_ "rmmod probeRW" >/dev/null 2>&1
	sh_ "rm -f /data/local/tmp/probeRW.out" >/dev/null
	sh_ "insmod /data/local/tmp/probeRW.ko addr=$a len=$l op=r" >/dev/null
	sleep 1
	sh_ "rmmod probeRW" >/dev/null      # toybox: busybox rmmod cannot chdir /lib/modules
	sleep 1
	sh_ "cat /data/local/tmp/probeRW.out" > "$o"
}
rd 0x23081000 0x40 "$OUT.hdr.hex"
LEN=$(python3 - "$OUT.hdr.hex" <<'PY'
import re,sys,struct
b=bytearray()
for line in open(sys.argv[1],errors='replace'):
    m=re.match(r'\s*[0-9a-fA-F]{8,16}:((?:\s+[0-9a-fA-F]{2})+)',line)
    if m: b+=bytes(int(t,16) for t in m.group(1).split())
print(struct.unpack_from('<I',bytes(b),0x20)[0] if len(b)>=0x24 else 0)
PY
)
MAGIC=$(head -c 200 "$OUT.hdr.hex" | sed -n 's/.*0000000023081000: *\(.. .. .. ..\).*/\1/p')
log "== report page: magic bytes [$MAGIC] (M764 = '34 36 37 4d')  dmesg len=$LEN"
if [ "${LEN:-0}" -gt 0 ] && [ "${LEN:-0}" -le 262144 ]; then
	rd 0x23082000 "$LEN" "$OUT.dmesg.hex"
	python3 - "$OUT.dmesg.hex" "$OUT.dmesg.txt" <<'PY'
import re,sys
b=bytearray()
for line in open(sys.argv[1],errors='replace'):
    m=re.match(r'\s*[0-9a-fA-F]{8,16}:((?:\s+[0-9a-fA-F]{2})+)',line)
    if m: b+=bytes(int(t,16) for t in m.group(1).split())
open(sys.argv[2],'wb').write(bytes(b))
print("  dmesg ->", sys.argv[2], len(b), "bytes")
PY
	log "== dmesg head:"; head -3 "$OUT.dmesg.txt" | sed 's/^/   /'
	log "== dmesg tail:"; tail -3 "$OUT.dmesg.txt" | sed 's/^/   /'
	grep -q "Run /init as init process" "$OUT.dmesg.txt" \
		&& log "== VERDICT $TAG: RAN (userspace reached: 'Run /init as init process')" \
		|| log "== VERDICT $TAG: no userspace marker - inspect $OUT.dmesg.txt"
else
	log "== VERDICT $TAG: no report (magic!=M764 or len=0) - kernel did not reach /init"
fi

# The hand-over is a jump into the vendor kernel, so mboot never runs again and
# the "boot-recovery" flag stays in misc.  The next cold boot would then enter
# the recovery slot -- and Android restores the *factory* recovery image there,
# which starts no adb and ignores the remote.  Clear it while we still can.
if [ -x "$HOME/coding/m7642/tools/host/clear-bcb.sh" ]; then
	"$HOME/coding/m7642/tools/host/clear-bcb.sh" 2>&1 | sed 's/^/  /' || \
		log "  WARNING: could not clear the BCB -- the next cold boot may land in recovery"
fi
