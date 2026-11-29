#!/bin/sh
# Load the WiFi stack in dependency order.  Written into the initramfs so every boot
# starts from the same state; individual modules can still be replaced at runtime
# (push the .ko over the shell, rmmod/insmod) without reflashing.
D=/lib/modules/$(uname -r)
[ -d "$D" ] || D=$(ls -d /lib/modules/* 2>/dev/null | head -1)
log() { echo "wifi-load: $*" > /dev/kmsg; }

for m in libgf128hash libarc4 libaes crypto_skcipher aead ctr ccm sha256 ecb gcm aes \
	 cfg80211 mac80211 mt76 mt76-usb mt76-connac-lib mt7615-common \
	 mt7663-usb-sdio-common mt7663u; do
	if [ -f "$D/$m.ko" ]; then
		insmod "$D/$m.ko" 2>/dev/null && log "loaded $m" || log "skip/failed $m"
	fi
done
log "done: $(lsmod | wc -l) modules"
