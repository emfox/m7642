docs: the AP itself says "802.1X authentication failed" -- and the vendor N9 is a 2023 build

Three things this round:

1. Firmware identity, which had never been checked properly: the _rebb N9 reports
   "7663mp1827, Build Time 20230421163319", i.e. a private 2023 build, newer than both the
   stock v3.1.1 (2020) and the 2019 _rebb image in linux-firmware.  A firmware that new
   explaining why it does not fully speak mt76's language is much more plausible than a
   driver bug.

2. The mixed pairing (vendor ROM patch + stock N9 + V3/UNI) does come up once: interface
   up, six BSS in the scan, association and four-way handshake complete, RX goes to 4222
   frames and the WTBL rate words are non-zero.  But it is not stable -- afterwards
   "ip link set wlan0 up" returns Connection timed out and even the auth frame stops being
   submitted.

3. The decisive evidence: the AP deauthenticates us with Reason 23 = IEEE8021X_FAILED.  So
   the AP does not accept our msg4, the first PTK-encrypted unicast frame.  That is the
   same fact as "the data path is closed", but stated from the AP's side.

Also recorded so it is not tried again: the laptop only hears the AP it is associated to,
not the TV's own transmissions; the frames captured at 01:33 with FromDS=1 and SA=the TV
are the AP relaying them, not the TV's PPDUs.  Watching the TV's own air traffic needs the
sniffer physically next to the TV.

Next: on the mixed pairing (where RX works), set sw_crypto=1 so mac80211 encrypts msg4 in
software -- if the AP then accepts us, the hardware PTK path is the root cause; if the
Reason 23 deauth persists, it is the key/descriptor content instead.
