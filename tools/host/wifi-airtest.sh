#!/bin/sh
# Did our WiFi frames actually reach the AP?
#
# The AP is a bridge: any *broadcast* frame we get onto the air (an ARP request
# is the easiest) is flooded to every bridge port -- including this board's own
# eth0.  So capture ARP on eth0 while sending from wlan0: if an ARP frame shows
# up with wlan0's MAC, the frame reached the AP; if nothing shows up, the
# firmware never transmitted it.
#
# This is the criterion that finally separated "the AP refuses to answer" from
# "the frame never left the chip" on 2026-12-01.
#
# Needs tcpdump on the board (apt-get install tcpdump).
BOARD=${BOARD:-192.168.10.61}
KEY=${KEY:-$HOME/coding/m7642-build/keys/id_m7642}
PEER=${PEER:-192.168.10.100}          # someone on the wired LAN to ARP for
SSH="ssh -F /dev/null -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=10"

$SSH root@$BOARD "
command -v tcpdump >/dev/null || { echo 'tcpdump missing: apt-get install tcpdump'; exit 1; }
mac=\$(cat /sys/class/net/wlan0/address)
echo \"wlan0 mac=\$mac  state=\$(wpa_cli -i wlan0 status 2>/dev/null | grep -m1 wpa_state | cut -d= -f2)\"
(timeout 14 tcpdump -i eth0 -n -e -w /tmp/air.pcap arp 2>/dev/null &)
sleep 2
ping -I wlan0 -c 3 -W1 $PEER >/tmp/air-ping.log 2>&1
sleep 12
mine=\$(tcpdump -r /tmp/air.pcap -n -e 2>/dev/null | grep -c \"\$mac\")
all=\$(tcpdump -r /tmp/air.pcap -n 2>/dev/null | wc -l)
echo \"arp frames captured on eth0: \$all\"
echo \"arp frames from wlan0's MAC: \$mine\"
tail -2 /tmp/air-ping.log
[ \"\$mine\" -gt 0 ] && echo 'VERDICT: frames DO reach the AP (bridge flooded them)' \
                    || echo 'VERDICT: frames never reached the AP (firmware did not transmit)'
"
