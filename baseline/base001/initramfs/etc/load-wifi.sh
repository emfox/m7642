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
# prefer_offload_fw for mt7615-common, switchable *without* a reflash.
#
# The vendor (and Android) run the OFFLOAD firmware: _rebb patch+N9, fw_ver V3,
# mcu_ops = uni_update_ops, WTBL 32 entries, STA records owned by the firmware.
# With =0 we load mt7663pr2h.bin, stay on fw_ver V2 / sta_update_ops and have 128
# WTBL entries (the add_bss print shows which one we are on).  =1 was tried once
# (wifi233): wlan0 registered but "ip link set wlan0 up" returned EIO and the box
# stopped answering ssh.  Keep it a marker file so both paths can be compared
# from the running system:  touch /data/local/m7642-offload   (= p26:/local/...)
PREF_OFFLOAD=0
if [ -f /data/local/m7642-offload ]; then
	PREF_OFFLOAD=1
fi
log "prefer_offload_fw=$PREF_OFFLOAD (marker /data/local/m7642-offload)"

# Any extra mt7615-common options, taken from a file so that module-parameter
# A/Bs need a reboot instead of a reflash (parameters that are read at probe time,
# e.g. wtbl32 or prefer_offload_fw, cannot be changed afterwards):
#   echo "wtbl32=1" > /data/local/m7642-extra-opts      (= p26:/local/...)
EXTRA_OPTS=""
if [ -f /data/local/m7642-extra-opts ]; then
	EXTRA_OPTS=$(tr '\n' ' ' < /data/local/m7642-extra-opts)
	log "extra mt7615-common options: $EXTRA_OPTS"
fi

# Per-module options.  Used for BOTH the /data copies and the image copies:
# before 2026-12-01 18:xx the /data branch passed no options at all, so a module
# pushed to /data/local/kmods silently ran with defaults -- and the default of
# prefer_offload_fw is 1, i.e. a different firmware pair and a different MCU ops
# set.  That is the "silently tested the wrong configuration" class of mistake.
opts_for() {
	case "$1" in
	# mt7615_common: do NOT skip mt7615_mcu_set_pm -- the firmware asserts
	# "EMI Wakup Fail" a second after start, and a skipped PM/EMI wake-up is the
	# obvious suspect (measured 2026-12-01).
	# prefer_offload_fw=0 keeps the vendor firmware pair (_rebb) and the
	# non-offload path: fw_ver V2, sta_update_ops, WTBL 128.  =1 loads the stock
	# upstream pair (mt7663pr2h.bin + mt7663_n9_v3.bin) which fails at
	# start_patch on this chip (measured 2026-12-01 18:3x).
	mt7615-common) echo "skip_set_pm=1 skip_protection=1 legacy_scan=0 prefer_offload_fw=$PREF_OFFLOAD no_qos=0 wtbl_valid_bits=1 $EXTRA_OPTS" ;;
	# mt76_usb: keep the per-event print off so the ring keeps the evidence.
	mt76-usb)      echo "m7642_mcu_dbg=0 all_hcca=0" ;;
	mt7663u)       echo "mstar_hif_reset_in_probe=1" ;;
	*)             echo "" ;;
	esac
}

for m in libgf128hash libarc4 libaes crypto_skcipher aead ctr ccm sha256 ecb gcm aes \
	 cfg80211 mac80211 mt76 mt76-usb mt76-connac-lib mt7615-common \
	 mt7663-usb-sdio-common mt7663u; do
	rm -f /tmp/$m.ko
	OPTS=$(opts_for "$m")
	if [ -n "$KDIR" ] && [ -f "$KDIR/$m.ko" ]; then
		insmod "$KDIR/$m.ko" $OPTS 2>/dev/null && log "loaded $m from /data${OPTS:+ ($OPTS)}" && continue
		log "$m: /data copy did not load, falling back to $D"
	fi
	if [ -z "$SRV" ]; then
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
