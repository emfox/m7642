#!/bin/bash
# preflight.sh -- machine-check the invariants that have cost real rescues.
#
# Every disaster today was a *checkable* fact, not a judgement call:
#
#   - mboot's recoverycmd no longer read the full 32 MiB (a rescue flash rewrites
#     it), so every image was loaded truncated and the box stopped at mboot's logo;
#   - the BCB said "boot-recovery" while the recovery slot held something that
#     cannot boot, so each power-on went straight back into it;
#   - the image on the stick / in the slot was identified by name, not by md5.
#
# So check them mechanically before a round instead of trusting anyone's memory
# (RULES.md section 0 and section 6.8).  Exit code 0 = safe to flash.
set -u
ROOT=$HOME/coding/m7642
TVSH=$ROOT/tools/host/tvsh.sh
OUT=$HOME/coding/m7642-build/out
fail=0
say(){ printf '%-46s %s\n' "$1" "$2"; }
bad(){ fail=1; say "$1" "$2"; }

echo "== preflight $(date +%T)"

# 1) Android reachable at all
if [ "$(timeout 40 $TVSH 'getprop sys.boot_completed' 2>/dev/null | tail -1)" = "1" ]; then
	say "android up" "PASS"
else
	bad "android up" "FAIL -- recover the box first (U-disk); do not flash blind"
	echo "== preflight: STOP"
	exit 1
fi

# 2) mboot environment: recoverycmd must read the whole container
ENVLOG=$HOME/coding/m7642-build/logs/preflight-env.log
$ROOT/tools/host/mboot-env.sh >"$ENVLOG" 2>&1
if grep -q "recoverycmd.*recovery 0x0*2000000" "$ENVLOG"; then
	say "env recoverycmd reads 32 MiB" "PASS"
else
	got=$(grep -o "recoverycmd[^\"]*" "$ENVLOG" | head -1)
	bad "env recoverycmd reads 32 MiB" "FAIL -- ${got:-not found}; run mboot-env.sh --fix"
fi
if grep -qE "WDT_ENABLE[[:space:]]+0" "$ENVLOG"; then
	say "env WDT_ENABLE = 0" "PASS"
else
	say "env WDT_ENABLE" "WARN -- check $ENVLOG"
fi
if grep -qE "MstarUpgrade_complete[[:space:]]+1" "$ENVLOG"; then
	say "env MstarUpgrade_complete = 1" "PASS"
else
	say "env MstarUpgrade_complete" "WARN -- a stick would force an upgrade again"
fi

# 3) BCB: must be clear before we start (it gets set by the flash step itself)
BCB=$($TVSH '/vendor/bin/busybox dd if=/dev/block/by-name/misc bs=13 count=1 2>/dev/null | /vendor/bin/busybox od -v -A n -c | tr -d " \n"')
case "$BCB" in
*boot-recovery*) bad "BCB clear" "FAIL -- misc says boot-recovery; run clear-bcb.sh" ;;
*) say "BCB clear" "PASS" ;;
esac

# 4) the known-good images still exist with their recorded md5
check_img(){ # <tag> <md5>
	if [ ! -f "$OUT/m7642-$1.img" ]; then bad "image $1 present" "FAIL -- missing"; return; fi
	got=$(md5sum "$OUT/m7642-$1.img" | cut -d' ' -f1)
	[ "$got" = "$2" ] && say "image $1 md5" "PASS" || bad "image $1 md5" "FAIL -- $got != $2"
}
check_img bl1 618c4cda4059841b2d7d122f38001193
check_img up7 45525a459c6f005d29c49340a9a70f7a

if [ $fail -ne 0 ]; then
	echo "== preflight: STOP (fix the FAILs above; see RULES.md section 0)"
	exit 1
fi
echo "== preflight: OK"
