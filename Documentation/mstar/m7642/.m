docs: first real capture of a data frame's header -- construction and key are both correct

The hdr[]/txwi[] instrumentation had never produced a recorded line.  Relaxing it
(the condition required a hw key, which silently hid the software-crypto case) and
adding an entry-point print in mt7663_usb_sdio_tx_prepare_skb() gives, for real
data frames: fc=0x8841 (QoS data + ToDS + protected), a1 = the AP's BSSID, a2 =
our MAC, a3 = the multicast DA, key=hw, and TXWI DW1 = 0x01cd0005 (wcid 1, long
format, hdr fmt 2, TID 0).

So two long-standing suspects are dead: mac80211 is not falling back to software
crypto, and the 802.11 header is not malformed.  The frame leaves the driver
correct and encrypted, and still nothing appears on the air, which confines the
problem to what the firmware/MAC does after receiving a correctly built MPDU.

Also recorded: our kernel has no ftrace (no /sys/kernel/debug/tracing), so
"was this function called" can only be answered with prints.
