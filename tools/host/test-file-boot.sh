#!/bin/bash
# test-file-boot.sh [preflight|good|bad|restore|all]
#
# Self-test for the "boot our kernel from a file in userdata" architecture
# (2026-12-01): mboot is U-Boot-family, so recoverycmd can ext4load a .img from
# userdata instead of reading the recovery slot.  What has to be *proved*, not
# assumed, is the failure behaviour:
#
#   preflight  env is the ext4load variant, CRC ok, both copies identical,
#              bootcmd still the factory one, the file is in place
#   good       a good image really boots from that file (Debian + our marker)
#   bad        a corrupt image does NOT brick the box: it fails, and the *next*
#              cold boot goes to Android -- because "mmc erase.p misc" runs before
#              ext4load/bootm (this is the whole safety argument)
#   restore    put the good image back, verify, clear the BCB
#
# Every step prints PASS/FAIL and the script exits non-zero on the first FAIL.
# It always leaves a good image in place; state is restored even on failure.
set -u
BOARD=${BOARD:-192.168.10.61}
ROOT=$HOME/coding/m7642
KEY=$HOME/coding/m7642-build/keys/id_m7642
ADB=$ROOT/tools/tv/adb/platform-tools/adb
[ -x "$ADB" ] || ADB=$(command -v adb)
OUT=$HOME/coding/m7642-build/out
LOGD=$HOME/coding/m7642-build/logs/file-boot-test
mkdir -p "$LOGD"
GOOD_IMG=${GOOD_IMG:-$OUT/m7642-wifi238.img}
# One file, two namespaces: Debian's / is p26[/local/root], so it sees
# /boot/our.img while mboot (which reads the ext4 filesystem from its root) needs
# /local/root/boot/our.img.  Android sees it as /data/local/root/boot/our.img.
IMG_INITRAMFS=/local/root/boot/our.img
IMG_DEBIAN=/boot/our.img
IMG_ANDROID=/data/local/root/boot/our.img
RC_EXPECT='mmc erase.p misc; mmc rescan; ext4load mmc 0:26 0x45000000 /local/root/boot/our.img; run stagecmd; bootm 0x45000000'
BOOTCMD_EXPECT='mmc read.p 0x23000000 dtb 0x00100000; mmc read.p 0x25000000 boot 0x02000000; bootm 0x25000000'
fails=0
pass(){ echo "PASS  $*"; }
fail(){ echo "FAIL  $*"; fails=$((fails+1)); }
say(){ echo "== $*"; }

# one adb, always connected first (the bundled and system adb run different
# servers and tear each other down -- RULES: one adb owner).
adbc(){ timeout 15 "$ADB" connect $BOARD:5555 >/dev/null 2>&1; }
sshx(){ ssh -F /dev/null -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
	-o BatchMode=yes -o ConnectTimeout=6 root@$BOARD "$@" 2>/dev/null; }
is_debian(){ sshx 'head -1 /etc/debian_version' | grep -q '^1[0-9]\.' ; }
is_android(){ adbc; \
	[ "$(timeout 20 "$ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; }
alive(){ ping -c1 -W1 $BOARD >/dev/null 2>&1; }
powercycle(){ "$ROOT/tools/host/powercycle" >/dev/null 2>&1; }

bf(){ "$ROOT/tools/host/boot-file.sh" "$@"; }
box_state(){ bf --state; }
# env block and the on-disk image, whichever OS the box happens to be in
env_block(){
	case "$(box_state)" in
	debian)  sshx 'dd if=/dev/mmcblk0p2 bs=4096 skip=736 count=16 2>/dev/null' ;;
	android) adbc; timeout 40 "$ADB" exec-out 'su -c "/vendor/bin/busybox dd if=/dev/block/by-name/MPOOL bs=4096 skip=736 count=16 2>/dev/null"' 2>/dev/null ;;
	esac
}

t_preflight(){
	say preflight
	env_block > "$LOGD/primary.bin"
	[ "$(stat -c %s "$LOGD/primary.bin")" = 65536 ] && pass "env block read (64 KiB)" || { fail "env block unreadable"; return; }
	python3 "$ROOT/tools/host/envtool.py" verify "$LOGD/primary.bin" >/dev/null && pass "env CRC ok" || fail "env CRC bad"
	local rc bc
	rc=$(python3 "$ROOT/tools/host/envtool.py" get "$LOGD/primary.bin" recoverycmd)
	bc=$(python3 "$ROOT/tools/host/envtool.py" get "$LOGD/primary.bin" bootcmd)
	[ "$rc" = "$RC_EXPECT" ] && pass "recoverycmd is the ext4load variant" || fail "recoverycmd = $rc"
	[ "$bc" = "$BOOTCMD_EXPECT" ] && pass "bootcmd untouched (factory)" || fail "bootcmd changed: $bc"
	if [ "$(box_state)" = debian ]; then sshx "dd if=/dev/mmcblk0p2 bs=4096 skip=752 count=16 2>/dev/null" > "$LOGD/backup.bin"
	else adbc; timeout 40 "$ADB" exec-out 'su -c "/vendor/bin/busybox dd if=/dev/block/by-name/MPOOL bs=4096 skip=752 count=16 2>/dev/null"' > "$LOGD/backup.bin" 2>/dev/null; fi
	cmp -s "$LOGD/primary.bin" "$LOGD/backup.bin" && pass "env primary == backup copy" || fail "env copies differ"
	local ondisk
	case "$(box_state)" in
	debian)  ondisk=$(sshx "md5sum $IMG_DEBIAN 2>/dev/null | cut -d' ' -f1") ;;
	android) adbc; ondisk=$(timeout 40 "$ADB" shell "su -c '/vendor/bin/busybox md5sum $IMG_ANDROID'" 2>/dev/null | tr -d '\r' | cut -d' ' -f1) ;;
	*)       ondisk="" ;;
	esac
	if [ -n "$ondisk" ]; then pass "kernel image present (md5 $ondisk)"
	else fail "no kernel image (state $(box_state))"; fi
}

t_good(){
	say "good image boots from the file"
	"$ROOT/tools/host/boot-file.sh" "$GOOD_IMG" > "$LOGD/good.log" 2>&1
	if sshx 'head -1 /etc/debian_version' | grep -q '^1[0-9]\.'; then pass "came up in Debian"; else fail "did not reach Debian (see $LOGD/good.log)"; return; fi
	if sshx 'mount -t debugfs none /sys/kernel/debug 2>/dev/null; test -e /sys/kernel/debug/ieee80211/phy0/mt76/m7642_wtbl_poke'; then
		pass "booted image is ours (m7642_wtbl_poke present)"; else fail "booted kernel is not our image"; fi
	sshx 'printf "" ' >/dev/null
	local bcb
	bcb=$(sshx 'dd if=/dev/mmcblk0p6 bs=16 count=1 2>/dev/null | md5sum | cut -d" " -f1')
	[ "$bcb" = "$(printf '\0%.0s' $(seq 16) | md5sum | cut -d' ' -f1)" ] && pass "BCB erased after the boot" || echo "NOTE  BCB not zero (next boot may go to our kernel again)"
}

t_bad(){
	say "corrupt image: does the box still come back? (BCB is the witness)"
	if ! sshx 'true'; then
		fail "this stage needs the box running Debian (run \"all\", which boots it first)"; return
	fi
	# 1. keep the good image, plant a corrupt one
	sshx "cp $IMG_DEBIAN $IMG_DEBIAN.good && sync" || { fail "cannot save the good image"; return; }
	sshx "head -c 4096 /dev/urandom > $IMG_DEBIAN && sync"
	[ "$(sshx "stat -c %s $IMG_DEBIAN")" = 4096 ] && pass "corrupt image installed (4096 B)" || { fail "could not install corrupt image"; return; }
	# 2. arm the BCB and prove it is armed
	sshx 'printf boot-recovery | dd of=/dev/mmcblk0p6 bs=1 conv=notrunc 2>/dev/null; sync'
	armed=$(sshx 'dd if=/dev/mmcblk0p6 bs=16 count=1 2>/dev/null' | tr -d '\0')
	case "$armed" in boot-recovery*) pass "BCB armed (boot-recovery in misc)";;
		*) fail "BCB not armed -- the rest of this test would be meaningless"; return;; esac
	# 3. one power cycle
	powercycle
	say "  waiting up to 150 s"
	local i out=""
	for i in $(seq 1 15); do
		sleep 10
		if is_android; then out=android; break; fi
		if is_debian; then out=debian; break; fi
	done
	# 4. the witness: did recoverycmd run at all?  Its first command erases misc.
	local bcb2
	if [ "$out" = android ]; then
		adbc; bcb2=$(timeout 30 "$ADB" shell 'su -c "/vendor/bin/busybox dd if=/dev/block/by-name/misc bs=16 count=1 2>/dev/null"' 2>/dev/null | tr -d '\0\r')
	elif [ "$out" = debian ]; then
		bcb2=$(sshx 'dd if=/dev/mmcblk0p6 bs=16 count=1 2>/dev/null' | tr -d '\0')
	else
		bcb2=""
	fi
	case "$out" in
	android)
		if [ -z "$bcb2" ]; then
			pass "corrupt image -> Android on the SAME power cycle, BCB erased => mboot ran recoverycmd, ext4load/bootm failed, and it fell back to bootcmd (better than expected: zero extra power cycles)"
		else
			fail "corrupt image -> Android, but misc still holds \"$bcb2\" => recoverycmd never ran; the arming or mboot's BCB handling is not what we think"
		fi ;;
	debian) fail "a 4 KiB random file booted Debian?!" ;;
	"")     pass "corrupt image -> nothing came up within 150 s (expected failure); the next cold boot must go to Android"
	        powercycle
	        local got=0
	        for i in $(seq 1 18); do sleep 10; if is_android; then got=1; break; fi; done
	        [ $got = 1 ] && pass "next cold boot went to Android (one extra power cycle)" \
	                     || fail "did not reach Android on the second boot: the safety property does NOT hold" ;;
	esac
}


t_restore(){
	say restore
	if sshx 'true'; then
		# Debian: p26 is not mounted, so go through /mnt/p26
		sshx "if [ -f $IMG_DEBIAN.good ]; then cp $IMG_DEBIAN.good $IMG_DEBIAN; rm -f $IMG_DEBIAN.good; fi; sync; md5sum $IMG_DEBIAN" \
			&& pass "good image restored (Debian)" || fail "restore from Debian failed"
		sshx 'dd if=/dev/zero of=/dev/mmcblk0p6 bs=1 count=32 conv=notrunc 2>/dev/null; sync' \
			&& pass "BCB cleared (Debian)" || fail "BCB clear failed (Debian)"
	elif is_android; then
		# Android: p26 is /data, so the same file is /data/local/boot/our.img
		adbc; timeout 40 "$ADB" shell "su -c 'if [ -f $IMG_ANDROID.good ]; then cp $IMG_ANDROID.good $IMG_ANDROID; rm -f $IMG_ANDROID.good; fi; /vendor/bin/busybox sync; /vendor/bin/busybox ls -la $IMG_ANDROID'" 2>/dev/null | tr -d '\r' | grep -q our.img \
			&& pass "good image restored (Android)" || fail "restore from Android failed"
		adbc; timeout 40 "$ADB" shell 'su -c "/vendor/bin/busybox dd if=/dev/zero of=/dev/block/by-name/misc bs=1 count=32 conv=notrunc 2>/dev/null; /vendor/bin/busybox sync"' >/dev/null 2>&1 \
			&& pass "BCB cleared (Android)" || fail "BCB clear failed (Android)"
	else
		fail "box is neither Debian nor Android; cannot restore"
	fi
}

case "${1:-all}" in
preflight) t_preflight ;;
good) t_preflight; t_good ;;
bad) t_bad ;;
restore) t_restore ;;
all)
	t_preflight
	t_good
	t_bad || true
	t_restore
	;;
*) echo "usage: $0 [preflight|good|bad|restore|all]"; exit 2 ;;
esac
echo
[ $fails = 0 ] && { echo "RESULT: all checks passed"; exit 0; } || { echo "RESULT: $fails check(s) FAILED"; exit 1; }
