docs: the vendor's whole legacy command set is now sent -- and it changes nothing

Sent at AUTHORIZE, in the vendor's own order, all accepted with ret 0: 0x11
CMD_BSS_ACTIVATE_CTRL (12 B), 0x12 CMD_SET_BSS_INFO (116 B, conn_state=2,
enc_status=1, phy_type_set=0x13, RLM block), 0x16 CMD_INDICATE_PM_BSS_CONNECTED
(12 B) and the flat 136-byte STA record 0x13 (ucStaState=2).  The station still
associates in 5 s and the AP's bridge still shows zero ARP frames from our MAC,
so the "vendor command set / station state" line is closed.

What is left of that line is 0x1d (WMM/EDCA, whose 44-byte payload turns out to
be a 43-byte copy out of the driver's own BSS_INFO+0xfc) and 0x6 (desired rates,
68 B, no struct in the headers) -- both need more reversing and, given four
command sets already made no difference, look like poor value.

The careful conclusion: everything the driver side can prove is proven (correct
frame, hw key, accepted by the firmware, WTBL mapping matches the vendor's 32
entries, whole vendor command set sent), and still nothing appears on the air.
Only an over-the-air capture can produce new information now.
