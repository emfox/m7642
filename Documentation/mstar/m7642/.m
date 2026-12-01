docs: air evidence -- broadcast frames are radiated (and relayed), unicast frames are not radiated at all

The board was associated to the same AP as the laptop in this capture, so the monitor saw
our own frames: 11 Mb/s, -50 dBm, DA broadcast, BSSID 80:ae:54:bd:64:4a, SA the TV, and
decoding the raw bytes gives FromDS=1 -- the AP forwarding our frame, i.e. it received and
decrypted it.

Then the control: tools/host/unicast-cap.sh starts the monitor first and makes the board
send ten *unicast* pings with a static neighbour, so the air carries no ARP and no
broadcast at all.  Result: zero frames from the TV, with hardware crypto and again with
software crypto (where length and MIC are computed in software, so the FCS cannot be the
reason tcpdump stays silent).

So management frames and broadcast data frames are radiated, unicast data frames are not
radiated at all -- from any endpoint, with any wcid, any Q_IDX, any w0 bits and either
crypto path.  The firmware refuses at the point of transmitting a unicast data frame.

Next: the vendor also sends 0x6 wlanoidSetDesiredRates (68 bytes) after association, which
gives the station its rate set.  Broadcast uses the BSS basic rate set, unicast needs the
station's -- and a station without a rate set has no rate to transmit at.  Its structure is
not in the headers, so it has to come out of the disassembly the way mqmFillAcQueParam did.
