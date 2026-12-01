docs: the firmware/ops pairing was wrong -- stock N9 now runs, RX comes alive

The suspicion that this hardware speaks a different dialect turned out to be right about
the pairing: we had been running the vendor _rebb firmware with mt76's V2/TLV ops, while
the vendor's own pairing is _rebb with V3/UNI ops.

Web search produced the missing piece: MT7663's ROM patch is shared between Wi-Fi and
Bluetooth behind a firmware semaphore, and when the patch is already up "start patch"
(cmd 0x07) is never answered -- "Message 00000007 timeout / Failed to start patch" -- which
upstream started treating as success in October 2026 (the btmtksdio and mt7663s series).
Treating it that way here lets the stock N9 image load.

Trying the vendor ROM patch (the one that matches this chip's ROM) with the stock N9 and
V3/UNI ops gives a much healthier baseline than anything before: wlan0 comes up without an
error, a scan returns six BSS, association and the four-way handshake complete
(PTK=CCMP GTK=CCMP), the WTBL entry finally has non-zero rate words -- and RX goes from
three packets ever to 4222.

What is left is our own TX: during a ping neither the netdev counter nor the submit
counter moves, so frames are dropped in mac80211 or in the driver's queueing, not by the
radio.

Also recorded: a route experiment ("ip route replace 192.168.10.100/32 dev wlan0") took
the SSH return path away and lost the board; reaching it from a second source address on
the host got it back.  Do not replace the gateway or the management host's /32 route.
