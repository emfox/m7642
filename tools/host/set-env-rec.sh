#!/bin/bash
# set-env-rec.sh -- restore the documented, self-healing recovery environment
#
# mboot-env.md section 7 designs this and section 4 records it being applied on
# 2026-11-20 (verified md5s in the doc).  rescue-fast.bin rewrites the
# environment every time it runs, so after any rescue this has to be redone --
# and that is what has been stranding the box all day:
#
#   recoverycmd = mmc erase.p misc; mmc read.p 0x23000000 dtb 0x00100000; \
#                 mmc read.p 0x25000000 recovery 0x02000000; run stagecmd; bootm 0x25000000
#
# Two things matter:
#   * the leading "mmc erase.p misc" is the self-heal: mboot has already decided
#     to boot recovery by the time it runs, so this boot is unaffected, but the
#     BCB is gone and the *next* power-on goes to bootcmd -> Android.  A failing
#     experiment then costs one power cycle instead of a U-disk + power-button.
#   * "run stagecmd" stages the factory kernel at 0x30000000, which our hand-over
#     stub copies to 0x20280000 (probes/handoff/abort-postmmu.S).  Without it the
#     stub jumps into garbage and every image dies at mboot's logo.
#
# The write path and offsets are the ones the doc verified: the environment lives
# at 0x9E0000/0x9F0000, i.e. MPOOL offsets 0x2E0000/0x2F0000 -> dd seek 736/752.
# (Writing the same absolute offsets through /dev/block/mmcblk0 is silently
# dropped on this ROM, and seek=46 is 0x2E000 bytes, not 0x2E0000 -- both mistakes
# were made and cost rescues on 2026-11-27.)
set -u
ROOT=$HOME/coding/m7642
TVSH=$ROOT/tools/host/tvsh.sh
ADB=$ROOT/tools/tv/adb/platform-tools/adb
TV=${TV:-192.168.10.61:5555}
TMP=$HOME/coding/m7642-build/logs/envfix-$(date +%H%M)
mkdir -p "$TMP"

# 2026-11-27 19:2x: the image is loaded to 0x45000000, not 0x25000000.  A 32 MiB
# read at 0x25000000 spans 0x25000000..0x27000000, which is mboot's own logo and
# display buffers (env: MI_BOOTLOGO_BUF_ADR=0x24E00000/16MiB,
# MI_DISP_AUTO_DOWNLOAD_ADR=0x25E0C000/0x32E000).  Loading there corrupts the
# panel (visible as "logo with the lower half in coloured garbage") and the box
# then hangs.  mboot's own compiled-in default avoids it:
#   mmc read.p 0x45000000 recovery 0x00800000; bootm 0x45000000
# Evidence and the four-way control (same payload, four command lines) are in
# Documentation/mstar/m7642/static/F-run-2026-11-27.md.
# 2026-11-27 20:4x: the `mmc read.p 0x23000000 dtb 0x00100000` step is GONE on
# purpose.  Our kernel is CONFIG_MSTAR_M7642_BUILTIN_DTB=y, but early_map_kernel()
# parses the x0 FDT pointer *before* setup_arch() can substitute the built-in tree
# (see probes/handoff/tramp-postmmu.S, _start_fdt).  With the factory dtb sitting
# at 0x23000000 the kernel therefore takes the *factory* bootargs -- no
# `m7642_dump_to_keep`, no `m7642_reset_after_dump`, no `m7642_init_sleep_ms` --
# so /init never dumps and never resets, and every image just hangs.  That is the
# whole "our images stopped booting" mystery of 2026-11-27 14:0x onward.
# Verified the same evening: without this step
#   rp6 -> RETURNED +20s, report magic 34 36 37 4d, dmesg 10445 B, RAN
#   bl1 -> RETURNED +27s, report magic 34 36 37 4d, dmesg 26973 B, RAN
RC='mmc erase.p misc; mmc read.p 0x45000000 recovery 0x02000000; run stagecmd; bootm 0x45000000'

echo "== reading the current environment (MPOOL seek 736 = primary)"
grab(){ timeout 60 $ADB -s $TV exec-out \
	"su -c '/vendor/bin/busybox dd if=/dev/block/by-name/MPOOL bs=4096 skip=$1 count=16 2>/dev/null'" \
	> "$2" 2>/dev/null; [ "$(stat -c %s "$2" 2>/dev/null || echo 0)" = "65536" ]; }
for k in 1 2 3; do timeout 10 $ADB connect $TV >/dev/null 2>&1; grab 736 "$TMP/primary.bin" && break; sleep 2; done
[ -f "$TMP/primary.bin" ] || { echo "set-env-rec: cannot read MPOOL"; exit 1; }
cp "$TMP/primary.bin" "$TMP/orig.bin"
python3 "$ROOT/tools/host/envtool.py" list "$TMP/primary.bin" | grep -E "recoverycmd|stagecmd|WDT_ENABLE|MstarUpgrade_complete"

echo "== building the new block"
python3 "$ROOT/tools/host/envtool.py" set "$TMP/primary.bin" "recoverycmd=$RC" >/dev/null
python3 "$ROOT/tools/host/envtool.py" verify "$TMP/primary.bin" || exit 1
python3 "$ROOT/tools/host/envtool.py" get "$TMP/primary.bin" recoverycmd

echo "== writing both copies (documented path: by-name/MPOOL, seek 736 / 752)"
for skip in 736 752; do
	timeout 60 $ADB -s $TV push "$TMP/primary.bin" /data/local/tmp/env-new.bin >/dev/null 2>&1
	timeout 60 $ADB -s $TV exec-out \
		"su -c '/vendor/bin/busybox dd if=/data/local/tmp/env-new.bin of=/dev/block/by-name/MPOOL bs=4096 seek=$skip count=16 conv=notrunc'" \
		2>&1 | tail -1
done
timeout 30 $ADB -s $TV exec-out "su -c '/vendor/bin/busybox sync; sync'" >/dev/null 2>&1

echo "== read back both copies"
for skip in 736 752; do
	echo -n "   seek=$skip md5: "
	$TVSH "dd if=/dev/block/by-name/MPOOL bs=4096 skip=$skip count=16 2>/dev/null | md5sum" | tail -1
done
echo -n "   file       md5: "; md5sum "$TMP/primary.bin" | cut -d' ' -f1
echo "== recoverycmd as the device sees it:"
$TVSH 'dd if=/dev/block/by-name/MPOOL bs=4096 skip=736 count=16 2>/dev/null | strings | grep -E "^(recoverycmd|stagecmd)="'
echo "== original block saved for rollback: $TMP/orig.bin"
