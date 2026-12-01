#!/bin/bash
# push-kmods.sh [--reboot|--live|--dry]
#
# Install freshly built modules into the board's /data/local/kmods (= p26:/local/kmods)
# instead of rebuilding a 32 MiB image.  initramfs/etc/load-wifi.sh prefers that
# directory over the copies inside the image, and now passes the same module
# options for both (fixed 2026-12-01 18:5x), so a driver change is:
#
#   make modules → cp *.ko → reboot            (~2 min, no image build, no slot write)
#
# --live tries to reload the stack in place (rmmod + insmod).  That used to hang
# the box (RULES section 10.3: the USB WiFi chip's re-probe wedged), so it is NOT
# the default; the reboot path is safe and only ~2 min.
set -u
BOARD=${BOARD:-192.168.10.61}
ROOT=$HOME/coding/m7642
K=$HOME/coding/m7642-build/kernel/linux-735-net
KEY=$HOME/coding/m7642-build/keys/id_m7642
ADB=$ROOT/tools/tv/adb/platform-tools/adb
[ -x "$ADB" ] || ADB=$(command -v adb)
SSH="ssh -F /dev/null -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=6 root@$BOARD"
MODS="mt76 mt76-usb mt76-connac-lib mt7615-common mt7663-usb-sdio-common mt7663u"

state(){ if $SSH 'true' 2>/dev/null; then echo debian; else echo android; fi; }
MODE=${1:---reboot}

echo "== building modules"
export PATH=$HOME/coding/m7642-build/toolchain/gcc13/bin:$PATH
make -C "$HOME/coding/m7642-build/kernel/linux-git" O="$K" ARCH=arm64 \
	CROSS_COMPILE=aarch64-buildroot-linux-gnu- -j"$(nproc)" modules 2>&1 | grep -E "error|warning: .*mt76" | head -5
for m in $MODS; do
	f=$(find "$K" -name "$m.ko" | head -1)
	[ -f "$f" ] || { echo "missing $m.ko"; exit 1; }
	echo "   $(stat -c %y "$f" | cut -d. -f1)  $m.ko  $(md5sum "$f" | cut -d' ' -f1)"
done
[ "$MODE" = --dry ] && exit 0

if [ "$(state)" = debian ]; then
	echo "== installing via /mnt/p26 (Debian)"
	for m in $MODS; do
		f=$(find "$K" -name "$m.ko" | head -1)
		$SSH "mkdir -p /mnt/p26; mountpoint -q /mnt/p26 || mount /dev/mmcblk0p26 /mnt/p26 >/dev/null 2>&1; mkdir -p /mnt/p26/local/kmods; cat > /mnt/p26/local/kmods/$m.ko" < "$f"
	done
	$SSH 'sync; ls -la /mnt/p26/local/kmods/; umount /mnt/p26 2>/dev/null'
else
	echo "== installing via adb (Android)"
	for m in $MODS; do
		f=$(find "$K" -name "$m.ko" | head -1)
		timeout 40 "$ADB" push "$f" /data/local/tmp/$m.ko >/dev/null 2>&1
		timeout 30 "$ADB" shell "su -c 'mkdir -p /data/local/kmods; cp /data/local/tmp/$m.ko /data/local/kmods/; rm -f /data/local/tmp/$m.ko; /vendor/bin/busybox sync'" >/dev/null 2>&1
	done
	timeout 30 "$ADB" shell 'su -c "ls -la /data/local/kmods/"' 2>/dev/null | tr -d '\r' | tail -6
fi

case "$MODE" in
--live)
	echo "== live reload: push the .ko into Debian, rmmod the stack, insmod again"
	echo "   (the modules live only in the initramfs, so /lib/modules is empty here)"
	$SSH 'mkdir -p /root/kmods'
	for m in $MODS; do
		f=$(find "$K" -name "$m.ko" | head -1)
		scp -F /dev/null -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
			-o BatchMode=yes "$f" root@$BOARD:/root/kmods/ >/dev/null 2>&1 || { echo "scp $m failed"; exit 1; }
	done
	# module options must mirror initramfs/etc/load-wifi.sh, or the reload silently
	# runs a different configuration than the image does
	OPTS_MC="skip_set_pm=1 skip_protection=1 legacy_scan=0 prefer_offload_fw=0 no_qos=0 wtbl_valid_bits=1"
	OPTS_USB="m7642_mcu_dbg=0 all_hcca=0"
	OPTS_U="mstar_hif_reset_in_probe=1"
	if [ -f /tmp/m7642-extra-opts ]; then :; fi
	$SSH "set -e
	for m in mt7663u mt7663_usb_sdio_common mt7615_common mt76_connac_lib mt76_usb mt76; do
		rmmod \$m 2>/dev/null || true
	done
	cd /root/kmods
	for m in mt76 mt76-usb mt76-connac-lib; do insmod \$m.ko || echo \"insmod \$m FAILED\"; done
	insmod mt7615-common.ko $OPTS_MC || echo 'insmod mt7615-common FAILED'
	insmod mt7663-usb-sdio-common.ko || echo 'insmod mt7663-usb-sdio-common FAILED'
	insmod mt7663u.ko $OPTS_U || echo 'insmod mt7663u FAILED'
	sleep 10
	ip -br link show wlan0 || echo 'no wlan0'
	dmesg | tail -5" 2>&1 | tail -14 ;;
*)
	echo "== reboot into the new modules"
	"$ROOT/tools/host/wifi-reboot.sh" 2>&1 | tail -2
	$SSH 'dmesg | grep -E "loaded (mt7615-common|mt7663u).*from /data" | head -3' ;;
esac
