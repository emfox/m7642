#!/bin/bash
# run-image.sh <tag> [--no-readback]
#
# LEGACY (2026-12-01 20:0x): this writes our image into the **recovery slot** and
# boots it through the BCB.  The normal way to run an image now is
#   tools/host/boot-file.sh <tag>
# which loads /boot/our.img from userdata through mboot's own ext4load, keeps the
# recovery slot factory, and needs no 32 MiB slot write.  See RULES.md section 1
# and Documentation/mstar/m7642/static/OLD-recovery-slot.md.
# Keep this script for the one case it is still good for: after a rescue stick
# rewrote the mboot env back to factory (so recoverycmd no longer points at the
# file), or when the box must come up through the probe/hand-off path.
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
TV=${TV:-192.168.10.61:5555}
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
	timeout 30 "${IR_SEND:-$(dirname "$0")/mi-ir-send.py}" --remote 电视 --key POWER >/dev/null 2>&1
	local i; for i in $(seq 1 60); do sleep 3; adb_reset; have && return 0; done; return 1
}

# Machine-check the invariants before touching the slot (RULES.md section 0).
# SKIP_PREFLIGHT=1 for the rare case where the check itself is what is being tested.
if [ "${SKIP_PREFLIGHT:-0}" != "1" ] && [ -x "$HOME/coding/m7642/tools/host/preflight.sh" ]; then
	"$HOME/coding/m7642/tools/host/preflight.sh" || { log "ABORT: preflight failed"; exit 6; }
fi

[ -f "$SRC" ] || { log "no image $SRC"; exit 1; }
IMG=$(md5sum "$SRC" | cut -d' ' -f1); SZ=$(stat -c %s "$SRC")
log "== $TAG md5=$IMG size=$SZ"

adb_reset
# adb over Wi-Fi drops for a second or two now and then; a single false negative used
# to send us into the recovery path, which then spun for minutes doing nothing.  Give
# the check five chances before believing it, and say what actually happened.
for i in 1 2 3 4 5; do
	have && break
	log "  android check $i/5 failed, retrying"
	sleep 4
	adb_reset
done
have || { log "device not on Android after 5 checks -> recovering"; recover || { log "ABORT: cannot reach Android"; exit 1; }; }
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

# Record the environment this run will actually boot under.  Forgetting it is
# what made 2026-11-27 look self-contradictory: the same image (ep4) came back in
# +20 s under a recoverycmd with <=2 big mmc reads and hung 3/3 under one with 3
# (dtb 1 MiB + recovery 32 MiB + stagecmd 32 MiB).  Without this line in every
# log the env is an untracked variable, and every "the image does not boot"
# verdict taken across a change of env is worthless.
RC_NOW=$(sh_ 'dd if=/dev/block/by-name/MPOOL bs=4096 skip=736 count=16 2>/dev/null | strings | grep -m1 "^recoverycmd="' | tr -d '\r')
log "env: ${RC_NOW:-<cannot read>}"
echo "$(ts) $TAG env: ${RC_NOW:-?}" >> "${OUT%/*}/runs.log" 2>/dev/null || true

[ "$NORB" = "--no-readback" ] || timeout 60 $ADB -s $TV push "$KO" /data/local/tmp/probeRW.ko >/dev/null 2>&1

# 3) boot -- and PROVE the box actually rebooted.
#
# 2026-11-27 18:4x: this step used to be `timeout 15 adb reboot recovery
# >/dev/null 2>&1`, i.e. both the output and the exit status were thrown away.
# The wireless adbd drops on this ROM, so the command can fail with
# "error: device ... not found" while the box keeps running Android; the wait
# loop below then reports "NO RETURN" and every image gets blamed for a command
# that never ran.  Three rounds (bl1, ep3, ep4) were measured that way before
# the failure was noticed -- `adb reboot recovery` had failed, uptime never went
# backwards, and the box was up the whole time.  So: verify the command, then
# verify the box actually went down, and only then start waiting for a return.
down_or_up(){	# true when the box is unreachable by BOTH ping and adb
	ping -c1 -W1 192.168.10.60 >/dev/null 2>&1 && return 1
	have && return 1
	return 0
}
UP0=$(sh_ 'cut -d. -f1 /proc/uptime' | tr -d ' \r')
log "== adb reboot recovery (uptime ${UP0}s)"
ok=0
for k in 1 2 3; do
	adb_reset
	out=$(timeout 20 $ADB -s $TV reboot recovery 2>&1); rc=$?
	if [ $rc -eq 0 ] && ! printf '%s' "$out" | grep -qi error; then ok=1; break; fi
	log "  reboot attempt $k failed (rc=$rc): $(printf '%s' "$out" | tail -1)"
	sleep 3
done
[ $ok = 1 ] || { log "ABORT: adb reboot recovery never succeeded -- NO VERDICT"; exit 5; }
down=0
for i in $(seq 1 25); do
	sleep 2
	down_or_up && { down=1; log "  device went down +$(( i * 2 ))s"; break; }
done
[ $down = 1 ] || { log "ABORT: box never went down after reboot recovery (uptime still $(sh_ 'cut -d. -f1 /proc/uptime' | tr -d ' \r')s) -- NO VERDICT"; exit 5; }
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
# "M764" is written two ways on this box and both mean the same thing: the
# kernel beacon and /init store the u32 0x4d373634, so the dump shows the bytes
# in little-endian order ('34 36 37 4d'); an older instrument stored the string
# itself, which shows as '4d 37 36 34'.  Comparing against one order only is how
# bbl6 -- a full, healthy run -- was reported as "kernel did not reach /init".
case "$MAGIC" in
	"34 36 37 4d"|"4d 37 36 34") MAGIC_OK=1 ;;
	*) MAGIC_OK=0 ;;
esac
log "== report page: magic bytes [$MAGIC] (M764 = '34 36 37 4d' or '4d 37 36 34')  dmesg len=$LEN"
if [ "$MAGIC_OK" = 0 ]; then
	log "   (not an M764 page: nothing of ours survived in DRAM)"
elif [ "${LEN:-0}" -le 0 ] || [ "${LEN:-0}" -gt 262144 ]; then
	# The page is ours but its length word is not a length: another writer owns
	# this layout.  Do not call that "did not reach /init" -- say what it is.
	log "   (M764 present but the length word is not usable -- page in a foreign layout)"
fi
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
	# Never concluded from the DRAM side alone: DRAM does not survive the power
	# cycle that recovers a hard hang, and the page can belong to another
	# writer.  The medium (bb-read.sh) is the only channel that dates a run.
	log "== VERDICT $TAG: no usable report page (magic=[$MAGIC] len=${LEN:-0})"
	log "   NOT a 'kernel did not reach /init' verdict -- read the medium: tools/host/bb-read.sh"
fi

# The hand-over is a jump into the vendor kernel, so mboot never runs again and
# the "boot-recovery" flag stays in misc.  The next cold boot would then enter
# the recovery slot -- and Android restores the *factory* recovery image there,
# which starts no adb and ignores the remote.  Clear it while we still can.
if [ -x "$HOME/coding/m7642/tools/host/clear-bcb.sh" ]; then
	"$HOME/coding/m7642/tools/host/clear-bcb.sh" 2>&1 | sed 's/^/  /' || \
		log "  WARNING: could not clear the BCB -- the next cold boot may land in recovery"
fi
