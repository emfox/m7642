docs: precise TX counters, and a correction -- the block is one specific frame, not "unicast"

Added m7642_txstat (submit/done totals plus every queue's ep/hw/head/tail/queued), which
replaces the print-capped instrumentation the previous conclusion rested on.  With real
counts:

  association:          submit 29 / done 29   (everything completes)
  automatic traffic:    completes fully while the queue is clean
  four unicast pings:   submit +8, done +2..3, then queued sticks at ~6 and tail freezes
  four multicast:       submit +4, done +0
  four broadcast:       submit +5, done +0

So the honest statement is *not* "unicast is broken and multicast works" (the earlier
claim came from tx-done prints that the 40-print cap had already silenced, and those
completions belonged to the management queue): it is "one frame that never completes
takes the head of the in-order queue, and everything behind it -- unicast, multicast or
broadcast -- waits for ever".

Re-measured with the counters, force_wcid (1/31/127/0), force_ep_idx (0..5, i.e. endpoints
4/5/6/9), q0, qidx_alt (Q_IDX 0x10, same as management), wtbl_w0_mask=0 and sw_crypto are
all negative, and the firmware's own MPDU counters for wcid 1 stay 0, so it drops the
frame before the MAC while management (ALT queue) keeps working.

Next step is to record the submit/complete sequence and name the first frame that never
completes, instead of enumerating frame classes.
