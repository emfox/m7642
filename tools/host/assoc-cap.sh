set -u
K=/home/emfox/coding/m7642-build/keys/id_m7642
B=/home/emfox/coding/m7642-build/out/assoc-$(date +%H%M%S).pcap
SSH="ssh -F /dev/null -i $K -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes root@192.168.10.61"
/sbin/iw dev mon0 del 2>/dev/null
/sbin/iw phy phy0 interface add mon0 type monitor || exit 1
ip link set mon0 up
( timeout 25 /usr/bin/tcpdump -i mon0 -y IEEE802_11_RADIO -w "$B" 2>/dev/null ) &
sleep 2
$SSH "pkill wpa_supplicant; sleep 1; wpa_supplicant -B -i wlan0 -c /root/wpa-pin.conf -Dnl80211 -f /tmp/cap.log; sleep 18; wpa_cli -i wlan0 status 2>/dev/null | grep -m1 wpa_state" >/dev/null 2>&1
wait
chmod 644 "$B"
/sbin/iw dev mon0 del 2>/dev/null
echo "file: $B"
python3 - "$B" <<'PY'
import struct,sys
f=open(sys.argv[1],'rb').read(); off=24; n=0
for _ in range(200000):
    if off+16>len(f): break
    ts,tu,incl,orig=struct.unpack('<IIII', f[off:off+16]); off+=16
    pkt=f[off:off+incl]; off+=incl
    if len(pkt)<4: continue
    rt=struct.unpack('<H',pkt[2:4])[0]; w=pkt[rt:]
    if len(w)<24: continue
    fc=w[0]; fl=w[1]; a1=w[4:10].hex(':'); a2=w[10:16].hex(':'); a3=w[16:22].hex(':')
    if 'b8:ab:62:09:23:7c' in (a1,a2,a3):
        typ=(fc>>2)&3; sub=(fc>>4)&15
        n+=1
        print(f"  tv fc={fc:02x} t={typ} s={sub} ToDS={fl&1} FromDS={(fl>>1)&1} len={len(w)} a1={a1} a3={a3}")
print("frames touching the TV:", n)
PY
