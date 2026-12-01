#!/bin/sh
# Bring wlan0 up, associate, and report whether the data path works.
# Runs against the *current* boot; pair with wifi-reboot.sh for A/B on configs.
#
# NOTE: re-associating inside a boot that already associated once usually fails
# (wpa_supplicant sits in SCANNING/INTERFACE_DISABLED for ever -- measured all
# day on 2026-12-01).  For any config A/B, run wifi-reboot.sh first.
BOARD=${BOARD:-192.168.10.61}
KEY=${KEY:-$HOME/coding/m7642-build/keys/id_m7642}
CONF=${CONF:-/root/wpa.conf}
SSH="ssh -F /dev/null -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=10"

$SSH root@$BOARD "
pkill wpa_supplicant 2>/dev/null; sleep 1
ip link set wlan0 up 2>/dev/null; sleep 1
ip addr add 192.168.10.77/24 dev wlan0 2>/dev/null
mkdir -p /run/wpa_supplicant
wpa_supplicant -B -i wlan0 -c $CONF -D nl80211 -f /tmp/wpa-test.log 2>/dev/null
for i in \$(seq 1 25); do
	s=\$(wpa_cli -i wlan0 status 2>/dev/null | grep -m1 wpa_state | cut -d= -f2)
	[ \"\$s\" = COMPLETED ] && break
	sleep 3
done
echo \"assoc=\$s\"
iw dev wlan0 info 2>/dev/null | grep -E 'channel|width'
ping -I wlan0 -c 4 -W2 192.168.10.1 2>&1 | tail -2
echo \"neigh: \$(ip neigh show dev wlan0 | head -2 | tr '\n' ' ')\"
ip -s link show wlan0 | tail -3
"
