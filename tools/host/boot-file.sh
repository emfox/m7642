#!/bin/bash
# boot-file.sh <tag|path.img> [--no-reboot]
# boot-file.sh --env | --env-factory | --env-check
# boot-file.sh --state
#
# Boot our kernel from a **file in userdata**, not from the recovery slot.
#
# mboot is U-Boot-family (it has ext4load/fatload, setenv/saveenv, itest, bootm,
# bootd, bootdelay), so recoverycmd can load a normal file from the ext4
# userdata partition.  The file is /boot/our.img as Debian sees it, which is
# /local/root/boot/our.img inside the filesystem mboot reads, and
# /data/local/root/boot/our.img from Android.
#
# Why this beats flashing the recovery slot (measured 2026-12-01 20:2x):
#   * the recovery slot keeps the factory image; Android restoring it is harmless
#   * replacing the kernel is a file copy, no 32 MiB raw slot write
#   * a corrupt image does not brick the box: recoverycmd's first command erases
#     the BCB, so the next cold boot goes to bootcmd -> Android.  Measured: with a
#     4 KiB random "kernel" the box came up in Android on the *same* power cycle.
# The one unrecoverable class of mistake left is a corrupt env block (mboot then
# falls back to its built-in default env, which cannot boot this board), so the
# env is only ever written here, with a rollback copy kept every time.
set -u
BOARD=${BOARD:-192.168.10.61}
ROOT=$HOME/coding/m7642
KEY=$HOME/coding/m7642-build/keys/id_m7642
ADB=$ROOT/tools/tv/adb/platform-tools/adb
[ -x "$ADB" ] || ADB=$(command -v adb)
TVSH=$ROOT/tools/host/tvsh.sh
# one adb, always connected first: the bundled adb and /usr/bin/adb run
# different servers and tear each other down (RULES: one adb owner).
adbc(){ timeout 15 "$ADB" connect $BOARD:5555 >/dev/null 2>&1; }
SSH="ssh -F /dev/null -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=6 root@$BOARD"
LOGD=$HOME/coding/m7642-build/logs/boot-file
mkdir -p "$LOGD"
IMG_DEBIAN=/boot/our.img
IMG_MBOOT=/local/root/boot/our.img
IMG_ANDROID=/data/local/root/boot/our.img
RC_FILE="mmc erase.p misc; mmc rescan; ext4load mmc 0:26 0x45000000 $IMG_MBOOT; run stagecmd; bootm 0x45000000"
RC_FACTORY="mmc erase.p misc; mmc read.p 0x45000000 recovery 0x02000000; run stagecmd; bootm 0x45000000"
NOBOOT=0

state(){ # debian | android | none
	if $SSH 'true' 2>/dev/null; then echo debian; return; fi
	adbc
	if [ "$(timeout 15 "$ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; then echo android; return; fi
	echo none
}
env_read(){ # -> $LOGD/primary.bin
	case "$(state)" in
	debian)  $SSH 'dd if=/dev/mmcblk0p2 bs=4096 skip=736 count=16 2>/dev/null' > "$LOGD/primary.bin" ;;
	android)
		timeout 60 "$TVSH" "/vendor/bin/busybox dd if=/dev/block/by-name/MPOOL bs=4096 skip=736 count=16 of=/data/local/tmp/env-primary.bin 2>/dev/null; /vendor/bin/busybox chmod 666 /data/local/tmp/env-primary.bin" >/dev/null 2>&1 || true
		timeout 30 "$ADB" pull /data/local/tmp/env-primary.bin "$LOGD/primary.bin" >/dev/null 2>&1 || true
		timeout 20 "$TVSH" "/vendor/bin/busybox rm -f /data/local/tmp/env-primary.bin" >/dev/null 2>&1 || true
		;;
	*) return 1 ;;
	esac
	[ "$(stat -c %s "$LOGD/primary.bin" 2>/dev/null)" = 65536 ]
}
env_write(){ # $1 = 64 KiB block
	case "$(state)" in
	debian)
		$SSH 'cat > /root/env-new.bin' < "$1"
		for skip in 736 752; do $SSH "dd if=/root/env-new.bin of=/dev/mmcblk0p2 bs=4096 seek=$skip count=16 conv=notrunc" >/dev/null 2>&1; done
		$SSH 'sync; rm -f /root/env-new.bin' ;;
	android)
		timeout 30 "$ADB" push "$1" /data/local/tmp/env-new.bin >/dev/null 2>&1
		for skip in 736 752; do timeout 60 "$TVSH" "/vendor/bin/busybox dd if=/data/local/tmp/env-new.bin of=/dev/block/by-name/MPOOL bs=4096 seek=$skip count=16 conv=notrunc; /vendor/bin/busybox sync" >/dev/null 2>&1; done
		timeout 30 "$TVSH" "/vendor/bin/busybox rm -f /data/local/tmp/env-new.bin" >/dev/null 2>&1 ;;
	*) return 1 ;;
	esac
}
arm_bcb(){
	case "$(state)" in
	debian)  $SSH 'printf boot-recovery | dd of=/dev/mmcblk0p6 bs=1 conv=notrunc 2>/dev/null; sync' ;;
	android) timeout 60 "$TVSH" "printf boot-recovery | /vendor/bin/busybox dd of=/dev/block/by-name/misc bs=1 conv=notrunc 2>/dev/null; /vendor/bin/busybox sync" >/dev/null 2>&1 ;;
	*) return 1 ;;
	esac
}

case "${1:-}" in
--state) state; exit 0 ;;
--env-check)
	env_read || { echo "cannot read env (state: $(state))"; exit 1; }
	python3 "$ROOT/tools/host/envtool.py" get "$LOGD/primary.bin" recoverycmd; exit 0 ;;
--env|--env-factory)
	WANT=$RC_FILE; [ "$1" = "--env-factory" ] && WANT=$RC_FACTORY
	env_read || { echo "cannot read env (state: $(state))"; exit 1; }
	cp "$LOGD/primary.bin" "$LOGD/rollback-$(date +%H%M%S).bin"
	python3 "$ROOT/tools/host/envtool.py" set "$LOGD/primary.bin" "recoverycmd=$WANT" >/dev/null
	# STAGE_ADDR 让 stagecmd 的暂存地址可改（04-boot-mboot.md §4：0x30000000 的 32 MiB
	# 与 MI_CM4_VOICE_ADR 0x30F00000、MI_DISP_FRC_R2_ADR 0x31D03000 重叠）。
	if [ -n "${STAGE_ADDR:-}" ]; then
		python3 "$ROOT/tools/host/envtool.py" set "$LOGD/primary.bin" \
			"stagecmd=mmc read.p $STAGE_ADDR boot 0x2000000" >/dev/null && \
			echo "== stagecmd -> mmc read.p $STAGE_ADDR boot 0x2000000"
	fi
	python3 "$ROOT/tools/host/envtool.py" verify "$LOGD/primary.bin" >/dev/null || { echo "ABORT: verify failed"; exit 1; }
	env_write "$LOGD/primary.bin" || { echo "ABORT: env write failed"; exit 1; }
	echo "== recoverycmd now:"; env_read && python3 "$ROOT/tools/host/envtool.py" get "$LOGD/primary.bin" recoverycmd
	echo "== rollback block: $(ls -t $LOGD/rollback-*.bin | head -1)"
	exit 0 ;;
--no-reboot) NOBOOT=1; shift ;;
esac

SRC=${1:?usage: boot-file.sh <tag|path.img> [--no-reboot]}
case "$SRC" in */*) ;; *) SRC=$HOME/coding/m7642-build/out/m7642-$SRC.img ;; esac
[ -f "$SRC" ] || { echo "no such image: $SRC"; exit 1; }
ST=$(state); [ "$ST" = none ] && { echo "box is neither Debian nor Android"; exit 1; }
echo "== state $ST, image $(basename "$SRC") md5 $(md5sum "$SRC" | cut -d' ' -f1)"

case "$ST" in
debian)
	if ! scp -F /dev/null -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes \
		"$SRC" root@$BOARD:/root/our.img >/dev/null 2>&1; then
		# minimal initramfs Debian images have neither sftp-server nor scp;
		# stream the image over the existing ssh connection instead.
		$SSH 'cat > /root/our.img' < "$SRC" || { echo "scp/ssh copy failed"; exit 1; }
	fi
	got=$($SSH 'mkdir -p /boot && cp /root/our.img /boot/our.img && sync && md5sum /boot/our.img | cut -d" " -f1; rm -f /root/our.img') ;;
android)
	timeout 60 "$ADB" push "$SRC" /data/local/tmp/our.img >/dev/null 2>&1 || { echo "adb push failed"; exit 1; }
	got=$(timeout 60 "$TVSH" "mkdir -p /data/local/root/boot; cp /data/local/tmp/our.img /data/local/root/boot/our.img; rm -f /data/local/tmp/our.img; /vendor/bin/busybox sync; /vendor/bin/busybox md5sum /data/local/root/boot/our.img" 2>/dev/null | tr -d '\r' | tail -1 | cut -d' ' -f1) ;;
esac
want=$(md5sum "$SRC" | cut -d' ' -f1)
[ "$got" = "$want" ] && echo "== image in place (md5 $got)" || { echo "ABORT: md5 mismatch (want $want got $got)"; exit 1; }
echo "== recoverycmd:"; env_read && python3 "$ROOT/tools/host/envtool.py" get "$LOGD/primary.bin" recoverycmd
[ "$NOBOOT" = 1 ] && { echo "== not rebooting (--no-reboot)"; exit 0; }
arm_bcb || { echo "ABORT: could not arm the BCB"; exit 1; }
echo "== BCB armed, power cycling"
"$ROOT/tools/host/powercycle" >/dev/null 2>&1
for i in $(seq 1 20); do
	sleep 10
	if $SSH 'true' 2>/dev/null; then echo "== back in Debian after $((i*10))s"; exit 0; fi
done
echo "== did not reach Debian within 200 s (a corrupt image lands in Android on the next boot)"; exit 1
