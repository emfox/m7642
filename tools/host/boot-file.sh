#!/bin/bash
# boot-file.sh <tag|path.img> [--no-reboot] [--env|--env-factory|--env-check]
#
# Boot our kernel from a **file in userdata** instead of the recovery slot.
#
# Why this is better than flashing the recovery slot (2026-12-01 20:0x, verified):
#   * the recovery slot keeps the factory image; Android restoring it is harmless
#   * replacing the kernel is `cp` of one file, no 32 MiB write to a raw slot
#   * the env line is `mboot`'s own `ext4load` (mboot is U-Boot-family: it has
#     ext4load/fatload, setenv/saveenv, itest, bootm, bootdelay)
#   * a bad image costs **one power cycle**, because `mmc erase.p misc` is the
#     first command of recoverycmd: this boot is unaffected, the next cold boot
#     finds no BCB and goes to bootcmd -> Android
#
# The one unrecoverable class of mistake is a corrupt env block (mboot then falls
# back to its built-in default env, which cannot boot this board): write it only
# with tools/host/envtool.py and keep the previous block (this script prints where
# it kept the rollback copy).
#
#   boot-file.sh wifi240              # stage + arm + power cycle
#   boot-file.sh --env-check          # just show what recoverycmd is now
#   boot-file.sh --env                # (re)write the ext4load recoverycmd
#   boot-file.sh --env-factory        # put the factory recoverycmd back
set -u
BOARD=${BOARD:-192.168.10.61}
KEY=$HOME/coding/m7642-build/keys/id_m7642
ROOT=$HOME/coding/m7642
SSH="ssh -F /dev/null -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=8 root@$BOARD"
IMG_PATH=/local/boot/our.img
RC_FILE="mmc erase.p misc; mmc rescan; ext4load mmc 0:26 0x45000000 $IMG_PATH; run stagecmd; bootm 0x45000000"
RC_FACTORY="mmc erase.p misc; mmc read.p 0x45000000 recovery 0x02000000; run stagecmd; bootm 0x45000000"
LOGDIR=$HOME/coding/m7642-build/logs/boot-file
mkdir -p "$LOGDIR"

env_read(){ $SSH 'dd if=/dev/mmcblk0p2 bs=4096 skip=736 count=16 2>/dev/null' > "$LOGDIR/primary.bin"; }
env_verify(){
	$SSH 'dd if=/dev/mmcblk0p2 bs=4096 skip=736 count=16 2>/dev/null' > "$LOGDIR/readback.bin"
	python3 "$ROOT/tools/host/envtool.py" verify "$LOGDIR/readback.bin" || return 1
	python3 "$ROOT/tools/host/envtool.py" get "$LOGDIR/readback.bin" recoverycmd
}

case "${1:-}" in
--env-check)
	env_read; python3 "$ROOT/tools/host/envtool.py" get "$LOGDIR/primary.bin" recoverycmd; exit 0 ;;
--env|--env-factory)
	WANT=$RC_FILE; [ "$1" = "--env-factory" ] && WANT=$RC_FACTORY
	env_read
	cp "$LOGDIR/primary.bin" "$LOGDIR/rollback-$(date +%H%M%S).bin"
	python3 "$ROOT/tools/host/envtool.py" set "$LOGDIR/primary.bin" "recoverycmd=$WANT" >/dev/null
	python3 "$ROOT/tools/host/envtool.py" verify "$LOGDIR/primary.bin" || { echo "ABORT: verify failed"; exit 1; }
	# reopen the read-only fd the shell holds on the same path
	$SSH "cat > /root/env-new.bin" < "$LOGDIR/primary.bin"
	for skip in 736 752; do
		$SSH "dd if=/root/env-new.bin of=/dev/mmcblk0p2 bs=4096 seek=$skip count=16 conv=notrunc" >/dev/null 2>&1
	done
	$SSH 'sync'
	echo "== recoverycmd now:"; env_verify
	echo "== rollback block: $(ls -t $LOGDIR/rollback-*.bin | head -1)"
	exit 0 ;;
--no-reboot) NOBOOT=1; shift ;;
*) NOBOOT=0 ;;
esac

SRC=${1:?usage: boot-file.sh <tag|path.img> [--no-reboot]}
case "$SRC" in */*) ;; *) SRC=$HOME/coding/m7642-build/out/m7642-$SRC.img ;; esac
[ -f "$SRC" ] || { echo "no such image: $SRC"; exit 1; }
echo "== image $(basename "$SRC") md5 $(md5sum "$SRC" | cut -d' ' -f1)"
$SSH 'rm -f /root/our.img'; scp -F /dev/null -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes "$SRC" root@$BOARD:/root/our.img >/dev/null 2>&1 || { echo "scp failed"; exit 1; }
$SSH 'mkdir -p /mnt/p26; mount /dev/mmcblk0p26 /mnt/p26 && mkdir -p /mnt/p26/local/boot && cp /root/our.img /mnt/p26/local/boot/our.img && sync && md5sum /mnt/p26/local/boot/our.img | cut -d" " -f1; umount /mnt/p26; rm -f /root/our.img'
echo "== recoverycmd:"; env_verify
[ "$NOBOOT" = 1 ] && { echo "== not rebooting (--no-reboot)"; exit 0; }
$SSH 'printf boot-recovery | dd of=/dev/mmcblk0p6 bs=1 conv=notrunc 2>/dev/null; sync; echo "== BCB armed"'
echo "== power cycling"
"$ROOT/tools/host/powercycle" >/dev/null 2>&1
for i in $(seq 1 20); do
	sleep 10
	if $SSH 'true' 2>/dev/null; then echo "== back in Debian after $((i*10))s"; exit 0; fi
done
echo "== did not come back within 200s (next cold boot goes to Android)"; exit 1
