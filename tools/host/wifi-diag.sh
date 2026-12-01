#!/bin/sh
# Collect everything we have needed so far to reason about mt7663u in one go.
# Read-only: it never changes the driver state, so it is safe to run any time.
#
#   tools/host/wifi-diag.sh [> file]
#
# Notes:
#  * /sys/kernel/debug/ieee80211/phy0/mt76/regidx + regval allow register
#    reads from userspace (write the hex address to regidx, cat regval).
#  * The firmware never sends tx_free/TXS, so the xmit-queues "tail" column
#    freezes by design -- treat it as noise, not as evidence.
BOARD=${BOARD:-192.168.10.61}
KEY=${KEY:-$HOME/coding/m7642-build/keys/id_m7642}
SSH="ssh -F /dev/null -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=10"

$SSH root@$BOARD '
set -- $(date +%s)
echo "=== board: uptime=$(cut -d. -f1 /proc/uptime)s debian=$(head -1 /etc/debian_version 2>/dev/null)"
echo "=== kernel: $(uname -r) $(uname -v | cut -c1-20)"
echo "=== wlan0: mac=$(cat /sys/class/net/wlan0/address 2>/dev/null) state=$(cat /sys/class/net/wlan0/operstate 2>/dev/null)"
echo "=== wpa: $(wpa_cli -i wlan0 status 2>/dev/null | grep -E "wpa_state|key_mgmt|pairwise_cipher" | tr "\n" " ")"
iw dev wlan0 link 2>/dev/null | sed -n 1,6p
iw dev wlan0 info 2>/dev/null | grep -E "channel|txpower"
echo "=== station:"
iw dev wlan0 station dump 2>/dev/null | grep -E "rx packets|tx packets|tx retries|tx failed|signal|authorized|bitrate"
echo "=== airtime: netdev stats"
grep wlan0 /proc/net/dev
echo "=== module params:"
for p in /sys/module/mt7615_common/parameters/* /sys/module/mt76_usb/parameters/* /sys/module/mt7663u/parameters/*; do
	[ -f "$p" ] && printf "%s=%s " "$(basename $p)" "$(cat $p 2>/dev/null)"
done
echo
echo "=== mt76 queues:"
mount -t debugfs none /sys/kernel/debug 2>/dev/null
cat /sys/kernel/debug/ieee80211/phy0/mt76/xmit-queues 2>/dev/null | tail -6
cat /sys/kernel/debug/ieee80211/phy0/mt76/rx-queues 2>/dev/null | tail -3
echo "=== dmesg highlights:"
dmesg | grep -E "mstar:|m7642:|Wifi ASSERT|timeout" | tail -25
echo "=== mcu commands (last 12):"
dmesg | grep "mcu cmd 0x" | tail -12
'
