docs: three real findings -- TX now works, a WTBL key-slot bug, and the GTK must be in the station entry

1. Implemented CMD_ID_SET_RX_FILTER (0x0A) with struct CMD_RX_PACKET_FILTER (68 bytes, which
   matches the trace's LEN 100 = 68 + 32).  mt76 never sent it.  After it: every data URB
   completes (submit 32/done 32 -> 43/43, where before they always stuck), and the router's
   /proc/net/arp now lists our MAC -- our broadcast ARP really reaches the wired LAN.  That
   is the first functional progress on TX since round 7.

2. Real bug found: mt7615_mac_wtbl_update_key() always writes slot 0 (addr + 30*4), but the
   WTBL key area is eight words, i.e. two 16-byte slots, and the hardware selects by the
   entry's KEY_IDX.  Installing a second key on the same entry therefore destroyed the
   first -- measured: after mirroring the group key into the station entry, the pairwise
   key was clobbered and TX died with "timed out waiting for pending tx", then wlan0
   disappeared.  Now the slot is chosen by key->keyidx & 1.

3. The group key also has to live in the station entry: the hardware looks the RX key up by
   the transmitter's WTBL entry, and for a broadcast from the AP that is the AP's station
   entry, not the BSS entry.  The vendor says so in its own log ("Always install gtk in
   same wtbl").  Implemented behind gtk_in_sta (on): "mstar: gtk mirrored into sta wcid 1".

State: TX works and reaches the LAN; RX still only sees 2 packets and the ping stays
INCOMPLETE.  Also noted: after repeated failures one AP began rejecting our authentication
(AUTH-REJECT status_code=1); the other AP (80:ae:54:bd:64:4a) associates normally.
