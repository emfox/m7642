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
TV=192.168.10.61:5555
FULL=0; [ "${1:-}" = "--full" ] && FULL=1

# archived truth (BASELINES.md section 0.5)
# The rescue/U-disk path writes only the *start* of these partitions (boot:
# 19,745,280 B, dtb: 23,283 B), so a whole-partition md5 legitimately differs.
# Compare a stable prefix instead, and record the value the box actually has the
# first time this runs ("TBD" = not yet measured; --record prints the doc rows).
# Measured on the box 2026-11-27 18:21 and again 19:24 (twice, unchanged), and
# equal to what the 11-19 eMMC archive implies.  These are now pass/fail values.
BOOT_FP=6734c79f52cb6c82f3c5d490729dc6da          # md5 of boot[0:16 MiB]  (measured)
DTB_FP=d47f1ef1315b9215d0b6f6972b9d9a27           # md5 of dtb[0:32 KiB]   (measured)
# Candidates computed OFFLINE from the 2026-11-19 eMMC archive (ref/emmcboot/
# e64.bin, md5 7e7a308f...) -- i.e. what the box had *then*, not now.  They are
# printed next to the TBD line so the operator can compare by eye; they are
# deliberately NOT used as pass/fail values, because a wrong baseline that
# prints MISMATCH would block a legitimate run.  Once one real device run has
# been recorded (`tvstate.sh --record`), move the measured value up into
# BOOT_FP/DTB_FP and delete these two lines.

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
		# no pass/fail value configured: neither PASS nor MISMATCH
		say "$name[0:$span]" "$act  (TBD -- no pass/fail value configured)"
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
# Two ways recoverycmd silently ruins every image, both measured on 2026-11-27
# (Documentation/mstar/m7642/static/F-run-2026-11-27.md sections 2 and 13):
#   * loading the image at 0x25000000 overlaps mboot's own logo/display buffers
#     (env MI_BOOTLOGO_BUF_ADR=0x24E00000/16MiB, MI_DISP_AUTO_DOWNLOAD_ADR=
#     0x25E0C000/0x32E000) -> panel shows "logo + half of it in garbage" and the
#     boot hangs.  mboot's own compiled-in default uses 0x45000000.
#   * `mmc read.p 0x23000000 dtb ...` puts the FACTORY dtb at 0x23000000, and
#     early_map_kernel() parses that pointer before setup_arch() can substitute
#     the built-in tree -> the kernel takes the factory bootargs, which have no
#     m7642_* switches -> /init never dumps and never resets -> silent hang.
# Both look exactly like "this image does not boot", so assert on them.
echo "$E" | grep -q "recoverycmd=.*0x25000000"         && bad "recoverycmd load address" "uses 0x25000000 (clobbers mboot logo buffers) -> set-env-rec.sh" || ok "recoverycmd load address != 0x25000000"
echo "$E" | grep -q "recoverycmd=.*mmc read.p 0x23000000 dtb" && bad "recoverycmd dtb read" "reads the factory dtb to 0x23000000 -> steals our cmdline -> set-env-rec.sh" || ok "recoverycmd does not steal the dtb"
# 地址不再写死：04-boot-mboot.md §4 指出 0x30000000 的 32 MiB 与
# MI_CM4_VOICE_ADR(0x30F00000)、MI_DISP_FRC_R2_ADR(0x31D03000) 重叠，暂存区要重新选址。
SC=$(echo "$E" | sed -n "s/^stagecmd=//p")
if echo "$SC" | grep -q "^mmc read.p 0x[0-9a-fA-F]\+ boot"; then
	ok "stagecmd present" "$SC"
else
	bad "stagecmd" "missing -> hand-over cannot work"
fi
echo "$E" | grep -q "verify=n"    && ok "verify=n" || bad "verify" "not 'n'; mboot may reject our unsigned image"
echo "$E" | grep -q "upgrade_mode=null" && ok "upgrade_mode=null" || bad "upgrade_mode" "not null; mboot may take the upgrade path"
w=$(echo "$E" | sed -n 's/^WDT_ENABLE=\(.*\)$/\1/p' | head -1)
say "WDT_ENABLE" "${w:-?} (factory value is 1; we do not change it)"

if [ $fail -ne 0 ]; then
	echo "== tvstate: MISMATCH -- fix the items above before trusting any baseline run"
	exit 1
fi
echo "== tvstate: TV-side state matches the baseline"
