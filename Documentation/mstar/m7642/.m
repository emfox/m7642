docs: the data frames are dropped inside mac80211, before the driver

Control group first: on the vendor pairing the AP does not deauthenticate us at all
(handshake at 9 s, still COMPLETED after 60 s, no deauth line), so the Reason 23 seen last
round belongs to the mixed pairing and "the port is not authorised" is not the general
explanation.

Then two local measurements:

 o the host's own tcpdump, on the same AP, sees no ARP or ICMP from our MAC while the board
   pings, so nothing of ours is being relayed.
 o instrumenting the driver's entry point (mt76_tx) shows probes during association and
   then, during a ping, two frames on one attempt and zero on another -- so the frames are
   mostly dropped inside mac80211 and never reach the driver.

The queue gate that could hold them after that point is mt76_txq_stopped(): q->stopped is
never set anywhere in the tree, q->blocked is only used by mt7921/7915/7996/7925, and the
remaining condition needs queued >= 224 while it measures 0 -- and the new "pending blocked"
counter stayed at zero, so the frames never even reached tx_pending.

Next: confirm the pushed modules are really the ones loaded (m7642_txstat disappeared from
debugfs, which suggests mt7615-common came from the image copy), then look at mac80211
itself -- whether the AC queues are stopped and whether ieee80211_txq_may_transmit() is
refusing the frames.
