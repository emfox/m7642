#!/bin/sh
# Unattended WiFi test: everything lands in /out so the host needs one "cat /out".
O=/out
: > $O
push() { nc 192.168.10.100 9100 < $O 2>/dev/null; }
say() { echo "== $*" >> $O; push; }

say "start"
# Capture our own USB traffic so it can be diffed against the vendor kernel's.
mkdir -p /sys/kernel/debug 2>/dev/null
mount -t debugfs none /sys/kernel/debug 2>/dev/null
if [ -c /sys/kernel/debug/usb/usbmon/1u ]; then
	cat /sys/kernel/debug/usb/usbmon/1u > /tmp/usbmon.txt 2>/dev/null &
	USBMON=$!
	say "usbmon started pid=$USBMON"
fi
timeout 20 ifconfig wlan0 down >>$O 2>&1
say "down rc=$?"
timeout -s KILL 40 ifconfig wlan0 up >>$O 2>&1
say "up rc=$?"
say "flags: $(cat /sys/class/net/wlan0/flags 2>/dev/null)"
say "trace:"; cat /trace >> $O 2>&1

# The driver's own pr_err traces are the useful part; grab them while they last.
say "dmesg:"; dmesg | grep -E "mt7615_start|mstar: start|mstar: mt76|-> |vendor request|up rc=" | head -30 >> $O 2>&1

printf 'ctrl_interface=/var/run/wpa_supplicant\nnetwork={\n ssid="zzz"\n psk="zcbm2576"\n}\n' > /tmp/d.conf
mkdir -p /var/run/wpa_supplicant
killall wpa_supplicant 2>/dev/null
timeout 20 wpa_supplicant -B -D nl80211 -i wlan0 -c /tmp/d.conf >>$O 2>&1
sleep 3
say "ctrl: $(ls /var/run/wpa_supplicant/ 2>&1)"
timeout 20 wpa_cli -p /var/run/wpa_supplicant -i wlan0 scan >> $O 2>&1
say "scan rc=$?"
sleep 10
say "results:"; timeout 20 wpa_cli -p /var/run/wpa_supplicant -i wlan0 scan_results >> $O 2>&1
say "status:";  timeout 20 wpa_cli -p /var/run/wpa_supplicant -i wlan0 status >> $O 2>&1
if [ -n "$USBMON" ]; then
	kill $USBMON 2>/dev/null
	say "usbmon control transfers (first 40):"
	grep -E "Co:|Ci:" /tmp/usbmon.txt 2>/dev/null | head -40 >> $O
	say "usbmon lines total: $(wc -l < /tmp/usbmon.txt 2>/dev/null)"
fi
say "operstate: $(cat /sys/class/net/wlan0/operstate 2>/dev/null) rx=$(cat /sys/class/net/wlan0/statistics/rx_packets 2>/dev/null)"
say "done"
