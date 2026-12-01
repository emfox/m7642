docs: data frames do go out -- only unicast is stuck, and that points at the PTK entry

Clean per-queue measurement: every frame of the association retires (q2 five, q4
twenty-six), and the first frame after it never does.

The post-association IPv6 multicast frames (hdr[3..6], qid 2, key=hw, wcid 1) show
"tx submit len 184 -> tx done status 0", so data frames are transmitted and completed
on the multicast/GTK path.  With static neighbours (nud permanent) so no ARP is
involved, unicast pings still wedge q2 by three frames each.  sw_crypto=1 changes
nothing.  So it is the unicast key, i.e. the PTK entry, not the frame class and not
the crypto implementation.

Added m7642_wtbl_dump to read the WTBL back: entry 1 shows w0=0x16000000 and
w2=0x00000040 (CCMP), so the entry is there; but reading the key area as
addr + 30*4 returns noise for every index, so that read path is not trustworthy and
nothing may be concluded from the key bytes themselves.

Next: compare what mt7615_mac_wtbl_update_key() writes for keyidx 0 (PTK) versus 1/2
(GTK) -- the 32-byte key area holds two 16-byte keys, so the slot offset matters --
and check whether mt7615_mac_wtbl_update_pk() puts the key length/type into w0/w2.  A
zero key length would leave the MAC unable to build the CCMP header, which drops the
frame and never completes the descriptor -- exactly the observed behaviour.
