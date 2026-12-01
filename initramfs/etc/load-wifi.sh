#!/bin/sh
# Load the WiFi stack in dependency order.  Written into the initramfs so every boot
# starts from the same state; individual modules can still be replaced at runtime
# (push the .ko over the shell, rmmod/insmod) without reflashing.
D=/lib/modules/$(uname -r)
[ -d "$D" ] || D=$(ls -d /lib/modules/* 2>/dev/null | head -1)
log() { echo "wifi-load: $*" > /dev/kmsg; }

# Modules pushed to /data/local/kmods win over the initramfs snapshot.  This is the
# point of the whole exercise: a driver change should be "build modules, push ~150 KB,
# reboot", not a 32 MB reflash.  /data is mmcblk0p26 and its node appears ~1.8 s in
# (RULES 7), so mount it here with a bounded retry.
mkdir -p /data
for i in 1 2 3 4 5 6 7 8 9 10; do
	mountpoint -q /data 2>/dev/null && break
	mount -t ext4 /dev/mmcblk0p26 /data 2>/dev/null && break
	sleep 1
done
KDIR=/data/local/kmods
[ -d "$KDIR" ] || KDIR=""
log "module source: ${KDIR:-initramfs} ${D}"

# Prefer freshly built modules served by the host, so a driver change needs only a
# reboot instead of reflashing the 32 MB image.
# Fetching modules at boot turned out to be unreliable (the network is not always
# up when we run, and a stale server copy silently overwrote the image's modules),
# so it is now opt-in: touch /etc/m7642-fetch-kmods to enable it.
SRV=${M7642_KMOD_SRV:-http://192.168.10.100:8099}
[ -f /etc/m7642-fetch-kmods ] || SRV=""
mkdir -p /tmp /var/run
# /init configures the network later; bring eth0 up here so the fetch can work.
ifconfig eth0 192.168.10.61 netmask 255.255.255.0 up 2>/dev/null
sleep 1
for m in libgf128hash libarc4 libaes crypto_skcipher aead ctr ccm sha256 ecb gcm aes \
	 cfg80211 mac80211 mt76 mt76-usb mt76-connac-lib mt7615-common \
	 mt7663-usb-sdio-common mt7663u; do
	rm -f /tmp/$m.ko
	if [ -n "$KDIR" ] && [ -f "$KDIR/$m.ko" ]; then
		insmod "$KDIR/$m.ko" 2>/dev/null && log "loaded $m from /data" && continue
		log "$m: /data copy did not load, falling back to $D"
	fi
	if [ -z "$SRV" ]; then
		# Say *why* a module did not load.  Before 2026-12-01 every insmod error
		# went to /dev/null, so a boot where the whole stack failed looked
		# exactly like one where WiFi was simply not wanted (measured: a boot
		# with /proc/modules empty and no message anywhere).
		# Per-module options.  mt7615_common: do NOT skip mt7615_mcu_set_pm --
		# the firmware asserts "EMI Wakup Fail" a second after start, and a
		# skipped PM/EMI wake-up is the obvious suspect (measured 2026-12-01).
		# mt76_usb: keep the per-event print off so the ring keeps the evidence.
		case "$m" in
		mt7615-common) OPTS="skip_set_pm=1 skip_protection=1 legacy_scan=0 prefer_offload_fw=0 no_qos=0 wtbl_valid_bits=1" ;;
		mt76-usb)      OPTS="m7642_mcu_dbg=0 all_hcca=0" ;;
		mt7663u)       OPTS="mstar_hif_reset_in_probe=1 no_qos=1" ;;
		*)             OPTS="" ;;
		esac
		if [ ! -f "$D/$m.ko" ]; then
			log "$m: MISSING ($D/$m.ko)"
		elif err=$(insmod "$D/$m.ko" $OPTS 2>&1); then
			log "loaded $m${OPTS:+ ($OPTS)}"
		else
			log "$m: insmod failed: $err"
		fi
		continue
	fi
	for try in 1 2 3 4 5 6 7 8 9 10; do
		if [ "$try" = 1 ] || [ "$try" = 4 ] || [ "$try" = 7 ]; then
			ifconfig eth0 192.168.10.61 netmask 255.255.255.0 up 2>/dev/null
		fi
		wget -q -T 3 -O /tmp/$m.ko "$SRV/$m.ko" 2>/dev/null && [ -s /tmp/$m.ko ] && break
		sleep 1
	done
	if [ -s /tmp/$m.ko ]; then
		if cmp -s /tmp/$m.ko "$D/$m.ko"; then
			log "$m: same as image"
		else
			cp /tmp/$m.ko "$D/$m.ko" 2>/dev/null && log "fetched $m (differs from image)"
		fi
	else
		log "$m: fetch failed, using image copy"
	fi
	if [ -f "$D/$m.ko" ]; then
		insmod "$D/$m.ko" 2>/dev/null && log "loaded $m" || log "skip/failed $m"
	fi
done
log "done: $(lsmod | wc -l) modules"

# Run the whole WiFi test unattended; the result lands in /out.
/etc/wifi-test.sh >/dev/null 2>&1 &
