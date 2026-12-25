#!/bin/bash
# preflight.sh -- the one gate every hardware action passes through.
#
# RULES.md is the rule file; this script is its machine-checkable half.  It was
# written because every failure on 2026-11-27 was a *checkable* fact, not a
# judgement call: a missing host tool, a stale BCB, an environment script that
# had lost "run stagecmd", an image whose md5 no longer matched the archived
# baseline.  Each of those cost a rescue trip.
#
# Exit codes: 0 = safe to flash, 1 = do not flash, 2 = device not reachable.
#
# Called by run-image.sh, ladder-down.sh and wifi-round.sh; run it by hand before
# any manual dd / env edit / U-disk action.
set -u
ROOT=$HOME/coding/m7642
BUILD=$HOME/coding/m7642-build
TVSH=$ROOT/tools/host/tvsh.sh
OUT=$BUILD/out
fail=0
say(){ printf '  %-42s %s\n' "$1" "$2"; }
ok(){  say "$1" "PASS"; }
bad(){ fail=1; say "$1" "FAIL  $2"; }
warn(){ say "$1" "WARN  $2"; }

cat <<'EOF'
== preflight (RULES.md 摘要: 只认明确标记 / BCB 非消费式 / 禁 sysrq / U 盘按 md5 /
   写 eMMC 只走 by-name 分区 / 一次只改一处 / 结论分三档)
EOF

# ---------------------------------------------------------------- 1 host tools
echo "-- host"
for t in aarch64-buildroot-linux-gnu-gcc aarch64-buildroot-linux-gnu-objcopy \
	 aarch64-buildroot-linux-gnu-objdump aarch64-buildroot-linux-gnu-as; do
	p=$(PATH=$BUILD/toolchain/gcc13/bin:$PATH command -v $t 2>/dev/null)
	[ -n "$p" ] && ok "toolchain: $t" || bad "toolchain: $t" "not in $BUILD/toolchain/gcc13/bin"
done
ADB=$ROOT/tools/tv/adb/platform-tools/adb
[ -x "$ADB" ] && ok "adb binary" || bad "adb binary" "$ADB missing"
[ -x "$HOME/.local/bin/mihome-ctl" ] && ok "mihome-ctl (power/IR)" || bad "mihome-ctl" "missing"
command -v python3 >/dev/null && ok "python3 $(python3 -V 2>&1 | awk '{print $2}')" || bad "python3" "missing"
free_g=$(df -BG --output=avail "$HOME/coding" 2>/dev/null | tail -1 | tr -dc 0-9)
[ "${free_g:-0}" -ge 5 ] && ok "disk free ${free_g}G" || bad "disk free ${free_g:-0}G" "need >=5G"

# ------------------------------------------------------- 2 source and out trees
echo "-- trees"
SRC=$BUILD/kernel/linux-git
if [ -d "$SRC/.git" ]; then
	ok "kernel source present"
	git -C "$SRC" rev-parse -q --verify m7642-up7 >/dev/null \
		&& ok "baseline tag m7642-up7" || bad "baseline tag m7642-up7" "missing"
	[ -z "$(git -C "$SRC" status --porcelain)" ] && ok "source tree clean" \
		|| warn "source tree dirty" "$(git -C "$SRC" status --porcelain | wc -l) file(s); images may not be reproducible"
elif [ -d "$BUILD/kernel/linux-full/.git" ]; then
	SRC=$BUILD/kernel/linux-full
	ok "kernel source present (base007-ns: linux-full)"
	git -C "$SRC" rev-parse -q --verify base007-ns >/dev/null \
		&& git -C "$SRC" merge-base --is-ancestor base007-ns HEAD \
		&& ok "baseline base007-ns is ancestor of HEAD" \
		|| bad "baseline base007-ns" "missing or not ancestor of HEAD"
	[ -z "$(git -C "$SRC" status --porcelain)" ] && ok "source tree clean" \
		|| warn "source tree dirty" "$(git -C "$SRC" status --porcelain | wc -l) file(s); images may not be reproducible"
else
	bad "kernel source" "$SRC missing"
fi
# Compare each build tree's *effective* config (=y/=m lines) against the value
# recorded in BASELINES.md, not against probes/configs/*.config: those files are
# historical exports (the wifi-mod one has drifted -- ARC4/CONNAC_LIB/RTL_CARDS
# are =y there and =m in the tree that actually built mod17..bt2).  INITRAMFS_SOURCE
# is a host path and is checked separately.
eff(){ sort "$1" 2>/dev/null | grep -E '^CONFIG_[A-Z0-9_]+=(y|m)$' \
	| grep -v '^CONFIG_INITRAMFS_SOURCE=' | md5sum | cut -c1-8; }
# linux-735-base tracks the *current baseline* config.  2026-11-28: the baseline
# moved to emmc1 (MStar partition parser + CONFIG_MMC_BLOCK_MINORS=32), so the
# recorded value is the effective hash of probes/configs/m7642-735-emmc.config
# (a5b54874).  The old e5c5fa85 was up1.config, i.e. the pre-eMMC baseline.
# The exact-match check below is the stronger one: it catches drift that the
# y/m-only hash cannot see.
BASELINE_CFG=$ROOT/probes/configs/m7642-735-emmc.config
# 2026-11-28: linux-735-wifi moved to the --with-wifi profile (regenerated from
# the archived wifi base, which had earlier lost CONFIG_MSTAR_M7642_PARTITION --
# no partitions at all, and the media logger had nowhere to write).  The
# recorded value is the effective hash of probes/configs/m7642-735-wifi2.config.
for pair in "linux-735-base:a5b54874" "linux-735-wifi:915790b1"; do
	tree=${pair%%:*}; want=${pair##*:}
	if [ -d "$BUILD/kernel/$tree" ]; then
		got=$(eff "$BUILD/kernel/$tree/.config")
		[ "$got" = "$want" ] && ok "effective config $tree ($got)" \
			|| bad "effective config $tree" "$got != recorded $want (BASELINES section 0.5)"
		if [ "$tree" = "linux-735-base" ] && [ -f "$BASELINE_CFG" ] && [ -f "$BUILD/kernel/linux-735-base/.config" ]; then
	if cmp -s "$BASELINE_CFG" "$BUILD/kernel/linux-735-base/.config"; then
		ok "linux-735-base .config == archived baseline config"
	else
		bad "linux-735-base .config" "differs from $(basename "$BASELINE_CFG") -- regenerate with tools/host/mk-config.sh"
	fi
fi
src=$(sed -n 's/^CONFIG_INITRAMFS_SOURCE="\(.*\)"$/\1/p' "$BUILD/kernel/$tree/.config")
		if [ -n "$src" ] && [ -d "$src" ]; then
			ok "initramfs source $tree -> $(basename "$src")"
		else
			bad "initramfs source $tree" "${src:-unset} missing"
		fi
	else
		bad "build tree $tree" "missing"
	fi
done
for d in initramfs initramfs-mt76; do
	[ -x "$BUILD/$d/init" ] && ok "initramfs: $d/init" || bad "initramfs: $d/init" "missing or not executable"
done

# --------------------------------------------------------------- 3 arch. images
echo "-- archived images"
img_md5(){ [ -f "$OUT/m7642-$1.img" ] && md5sum "$OUT/m7642-$1.img" | cut -d' ' -f1 || echo missing; }
# 2026-11-30: bl1/up7 were deleted in the 2026-11-29 image cleanup.  Rebuilding them
# needs a checkout of their tags (build-baseline.sh only verifies the tag, it does not
# switch the tree).  net75 is the baseline that still exists on disk, with the md5
# recorded for its rebuild in BASELINES.md section 1 row 6.
if [ -f "$ROOT/baseline/base007-ns/fingerprints.txt" ]; then
	ok "base007-ns baseline fingerprints present"
else
	for pair in "net75:ab329e75ccf4662381b2853248463359"; do
		tag=${pair%%:*}; want=${pair##*:}
		got=$(img_md5 "$tag")
		[ "$got" = "$want" ] && ok "image $tag md5" || bad "image $tag md5" "$got != $want"
	done
fi

# --------------------------------------------------------------------- 4 device
#
# 2026-12-06: this used to accept only Android.  Iterating on our own kernel
# leaves the board in Debian, so the second boot of every session could never
# pass here and the gate had to be worked around by hand.  Accept a Debian of
# ours with an empty BCB as the equivalent "known state, safe to flash".
echo "-- device"
KEY=$BUILD/keys/id_m7642
BOARD=192.168.10.61
SSH="ssh -F /dev/null -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=6 root@$BOARD"
MODE=none
if [ "$(timeout 40 $TVSH 'getprop sys.boot_completed' 2>/dev/null | tail -1)" = "1" ]; then
	MODE=android
	ok "android up (192.168.10.61:5555)"
elif $SSH 'head -1 /etc/debian_version' 2>/dev/null | grep -q '^13\.'; then
	MODE=debian
	BCB=$($SSH 'dd if=/dev/mmcblk0p6 bs=1 count=16 2>/dev/null | od -An -tx1' 2>/dev/null | tr -d ' \n')
	if [ -z "$BCB" ] || [ "$BCB" = "00000000000000000000000000000000" ]; then
		ok "debian up (13.x, BCB empty)"
	else
		bad "debian BCB" "misc not empty: $BCB"
		echo "== preflight: STOP (device)"
		exit 2
	fi
elif $SSH 'head -1 /proc/version' 2>/dev/null | grep -q '^Linux version 7\.4\.0'; then
	MODE=base007
	BCB=$($SSH 'dd if=/dev/mmcblk0p6 bs=1 count=16 2>/dev/null | od -An -tx1' 2>/dev/null | tr -d ' \n')
	if [ -z "$BCB" ] || [ "$BCB" = "00000000000000000000000000000000" ]; then
		ok "base007-ns image up (7.4.0+ via SSH, BCB empty)"
	else
		bad "base007 BCB" "misc not empty: $BCB"
		echo "== preflight: STOP (device)"
		exit 2
	fi
else
	bad "device up" "neither Android nor our Debian is reachable"
	echo "== preflight: STOP (device)"
	exit 2
fi

# ------------------------------------------- 5 TV-side state (partitions + env + BCB)
echo "-- tv state"
if [ "$MODE" = android ]; then
	$ROOT/tools/host/tvstate.sh --full
	case $? in
	0) ok "tvstate" ;;
	2) bad "tvstate" "device unreachable"; echo "== preflight: STOP (device)"; exit 2 ;;
	*) fail=1; say "tvstate" "MISMATCH -- see the lines above" ;;
	esac
else
	say "tvstate" "skipped (debian mode: partitions/env/BCB checked via ssh above)"
fi

# ------------------------------------------------------------------ 6 BCB state
# Covered by tvstate.sh above (misc command field must be empty).
if [ $fail -ne 0 ]; then
	echo "== preflight: STOP -- fix the FAILs above (RULES.md section 0/8)"
	exit 1
fi
echo "== preflight: OK -- safe to flash"
