#!/bin/bash
# tvstate.sh -- the TV-side state a baseline run depends on (reusable check).
#
# A baseline is not just (git tag, config): it also needs the *box* to be in a
# known state.  Everything below has cost time or a rescue when it was wrong:
#
#   boot  partition   the factory boot image; env stagecmd pre-stages it to
#                     0x30000000 and our hand-over stub copies it to 0x20280000
#                     and enters it.  Wrong content -> every image dies silently.
#   dtb   partition   mboot always loads it to 0x23000000; our kernel ignores it
#                     (CONFIG_MSTAR_M7642_BUILTIN_DTB) but it must be readable.
#   recovery partition  where our image runs from; at rest Android restores the
#                     factory image (7c2f467b...), during a round it is ours.
#   misc  partition   BCB.  "boot-recovery" is non-consuming -> a stale flag means
#                     every power-on goes back into the recovery slot.
#   env (MPOOL)       recoverycmd must carry "mmc erase.p misc" (self-heal) and
#                     "run stagecmd" (staging); verify=n; upgrade_mode=null.
#   partition table   p2 MPOOL 14336, p7 recovery 120832, p8 boot 186368 -- the
#                     environment lives at MPOOL+0x2E0000/0x2F0000 and writing the
#                     whole-disk device instead is silently dropped.
#
# Usage: tvstate.sh [--full]      (--full also md5s the whole recovery slot: ~30 s)
# Exit:  0 all as expected, 1 a mismatch (printed), 2 device unreachable.
set -u
ROOT=$HOME/coding/m7642
ADB=$ROOT/tools/tv/adb/platform-tools/adb
TVSH=$ROOT/tools/host/tvsh.sh
TV=192.168.10.60:5555
FULL=0; [ "${1:-}" = "--full" ] && FULL=1

# archived truth (BASELINES.md section 0.5)
# The rescue/U-disk path writes only the *start* of these partitions (boot:
# 19,745,280 B, dtb: 23,283 B), so a whole-partition md5 legitimately differs.
# Compare a stable prefix instead, and record the value the box actually has the
# first time this runs ("TBD" = not yet measured; --record prints the doc rows).
BOOT_FP=00000000000000000000000000000000          # md5 of boot[0:16 MiB]  -- TBD
DTB_FP=00000000000000000000000000000000           # md5 of dtb[0:32 KiB]   -- TBD
REC_FACTORY=7c2f467bbda49053951c0ce547d11a00     # 32 MiB read of the factory recovery slot

fail=0
say(){ printf '  %-40s %s\n' "$1" "$2"; }
ok(){ say "$1" "PASS"; }
bad(){ fail=1; say "$1" "MISMATCH  $2"; }

timeout 10 $ADB connect $TV >/dev/null 2>&1
if [ "$(timeout 40 $TVSH 'getprop sys.boot_completed' 2>/dev/null | tail -1)" != "1" ]; then
	echo "== tvstate: device not reachable (adb/$TV, boot_completed != 1)"
	exit 2
fi

echo "-- partitions (start LBA / size in 512 B sectors)"
$TVSH 'for p in 2 7 8; do printf "  p%s start=%s size=%s\n" $p "$(cat /sys/class/block/mmcblk0p$p/start)" "$(cat /sys/class/block/mmcblk0p$p/size)"; done'
P2=$($TVSH 'cat /sys/class/block/mmcblk0p2/start' | tail -1)
P7=$($TVSH 'cat /sys/class/block/mmcblk0p7/start' | tail -1)
P8=$($TVSH 'cat /sys/class/block/mmcblk0p8/start' | tail -1)
[ "$P2" = "14336" ] && ok "p2 MPOOL start 14336" || bad "p2 MPOOL start" "$P2 != 14336"
[ "$P7" = "120832" ] && ok "p7 recovery start 120832" || bad "p7 recovery start" "$P7 != 120832"
[ "$P8" = "186368" ] && ok "p8 boot start 186368" || bad "p8 boot start" "$P8 != 186368"

echo "-- boot / dtb (what the hand-over depends on)"
B=$($TVSH '/vendor/bin/busybox dd if=/dev/block/by-name/boot bs=1M count=16 2>/dev/null | /vendor/bin/busybox md5sum' | awk '{print $1}' | tail -1)
D=$($TVSH '/vendor/bin/busybox dd if=/dev/block/by-name/dtb bs=1024 count=32 2>/dev/null | /vendor/bin/busybox md5sum' | awk '{print $1}' | tail -1)
for pair in "boot:${B:-?}:$BOOT_FP:16 MiB" "dtb:${D:-?}:$DTB_FP:32 KiB"; do
	name=${pair%%:*}; rest=${pair#*:}; act=${rest%%:*}; rest=${rest#*:}; want=${rest%%:*}; span=${rest##*:}
	if [ "$want" = "00000000000000000000000000000000" ]; then
		say "$name[0:$span]" "$act  (TBD -- record this)"
	elif [ "$act" = "$want" ]; then
		ok "$name[0:$span]"
	else
		bad "$name[0:$span]" "$act != $want"
	fi
	if [ "${1:-}" = "--record" ]; then
		echo "     doc row:  $name  md5($span) = $act"
	fi
done

echo "-- recovery slot"
R4=$($TVSH '/vendor/bin/busybox dd if=/dev/block/by-name/recovery bs=4096 count=1 2>/dev/null | /vendor/bin/busybox md5sum' | awk '{print $1}' | tail -1)
if [ "$FULL" = 1 ]; then
	R=$($TVSH '/vendor/bin/busybox dd if=/dev/block/by-name/recovery bs=4096 2>/dev/null | /vendor/bin/busybox md5sum' | awk '{print $1}' | tail -1)
	[ "$R" = "$REC_FACTORY" ] && ok "recovery slot == factory" || say "recovery slot" "ours/other ($R) -- expected during a round"
else
	say "recovery slot head" "$R4 (use --full for the whole slot)"
fi

echo "-- misc / BCB"
BCB=$($TVSH '/vendor/bin/busybox dd if=/dev/block/by-name/misc bs=13 count=1 2>/dev/null | /vendor/bin/busybox od -v -A n -c | tr -d " \n"')
case "$BCB" in
*boot-recovery*) bad "BCB" "boot-recovery -> tools/host/clear-bcb.sh" ;;
*) ok "BCB clear" ;;
esac

echo "-- mboot env (MPOOL+0x2E0000)"
E=$($TVSH 'dd if=/dev/block/by-name/MPOOL bs=4096 skip=736 count=16 2>/dev/null | strings')
echo "$E" | grep -q "recoverycmd=.*mmc erase.p misc" && ok "recoverycmd self-heal" || bad "recoverycmd" "no 'mmc erase.p misc' -> set-env-rec.sh"
echo "$E" | grep -q "recoverycmd=.*run stagecmd"      && ok "recoverycmd stages the factory kernel" || bad "recoverycmd" "no 'run stagecmd' -> set-env-rec.sh"
echo "$E" | grep -q "^stagecmd=mmc read.p 0x30000000 boot" && ok "stagecmd present" || bad "stagecmd" "missing -> hand-over cannot work"
echo "$E" | grep -q "verify=n"    && ok "verify=n" || bad "verify" "not 'n'; mboot may reject our unsigned image"
echo "$E" | grep -q "upgrade_mode=null" && ok "upgrade_mode=null" || bad "upgrade_mode" "not null; mboot may take the upgrade path"
w=$(echo "$E" | sed -n 's/^WDT_ENABLE=\(.*\)$/\1/p' | head -1)
say "WDT_ENABLE" "${w:-?} (factory value is 1; we do not change it)"

if [ $fail -ne 0 ]; then
	echo "== tvstate: MISMATCH -- fix the items above before trusting any baseline run"
	exit 1
fi
echo "== tvstate: TV-side state matches the baseline"
