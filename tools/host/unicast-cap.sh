set -u
K=/home/emfox/coding/m7642-build/keys/id_m7642
B=/home/emfox/coding/m7642-build/out/uni-$(date +%H%M%S).pcap
SSH="ssh -F /dev/null -i $K -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes root@192.168.10.61"
/sbin/iw dev mon0 del 2>/dev/null
/sbin/iw phy phy0 interface add mon0 type monitor || exit 1
ip link set mon0 up
( timeout 30 /usr/bin/tcpdump -i mon0 -y IEEE802_11_RADIO -w "$B" 2>/dev/null ) &
sleep 2
$SSH "ip neigh replace 192.168.10.100 lladdr 10:51:07:88:cc:f0 dev wlan0 nud permanent
      sleep 1
      for i in \$(seq 1 10); do ping -I wlan0 -c1 -W1 192.168.10.100 >/dev/null 2>&1; sleep 1; done" >/dev/null 2>&1
wait
chmod 644 "$B"
/sbin/iw dev mon0 del 2>/dev/null
echo "file: $B"
echo -n "from TV (any): "; /usr/bin/tcpdump -r "$B" -n -e 2>/dev/null | grep -c "b8:ab:62:09:23:7c"
echo -n "broadcast from TV: "; /usr/bin/tcpdump -r "$B" -n -e 2>/dev/null | grep "b8:ab:62:09:23:7c" | grep -c "DA:ff:ff:ff:ff:ff:ff"
echo -n "ACKs seen: "; /usr/bin/tcpdump -r "$B" -n 2>/dev/null | grep -c "Ack"
