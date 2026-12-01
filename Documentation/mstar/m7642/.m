docs: 0x1d, wlan-index swap and every data endpoint -- all negative, scope narrowed

Implemented and sent CMD_UPDATE_WMM_PARMS (0x1d) with a standard 802.11 EDCA set:
the firmware accepts it (ret 0) but data frames still never complete their URB, and
a wrong payload once hung the firmware (ordered send timeout, then association
timeouts), so it stays off by default.

Then the two structural alternatives:
 o force_wcid (new module param) sends data frames with another WTBL entry -- the
   station entry, the BSS entry (31/127, the one broadcast uses) and entry 0 all
   behave identically: queue grows, no ACK.  So it is not the WTBL entry.
 o force_ep_idx 0..5 covers endpoints 4 (MCU), 5, 6 (driver default) and 9
   (management, which completes fine): every one of them wedges on data frames.  So
   it is not the endpoint.

Also verified the TXWI FRAME_TYPE encoding matches the vendor's (type<<4|subtype):
our data frame's DW2 low byte is 0x28 = data/0/multicast.

Net picture: management frames go out on the same endpoint, with the same TXWI
format and through the same USB path; data frames are refused by the firmware for
any wcid, endpoint, rate or TX-status setting.  What is left is firmware-internal
data-path state -- either an initialisation we still do not send (0x1d's real layout
has to come out of the disassembly rather than a guess, and the other STA-related
commands 0x25/0x28 were never compared) or a pre-transmit check of its own.
