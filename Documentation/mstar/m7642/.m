docs: single-frame protocol -- the first data frame after association is the one that wedges

Because mt76u_tx_status_worker retires entries strictly in order, one frame that never
completes blocks everything behind it, whatever the class -- so every class-based test
after such a frame measured only "the queue is already stuck".  The protocol is now: one
reboot, one step, compare m7642_txstat before and after.

Measured that way: association retires all 28-34 frames it sends; the first data frame
after it (a single ICMP echo with a static neighbour) is submitted and never completed,
and clearing the PTK entry first (wtbl_poke "1 0 0x0") does not change that.

So the firmware stops consuming the data queue (q2) right after association while the
management queue (q4) keeps working, and it is not the key, the wcid, the endpoint, the
TXWI queue index, the extra w0 bits or software/hardware crypto -- all re-measured with
the real counters.

New instruments this round: m7642_txstat (submit/done totals, per-queue ep/hw/head/tail)
and m7642_txlog (the last 64 submissions, listing the ones that never completed with
their length, frame control and receiver address; the 802.11 header sits at +68, not at
the TXWI size of 64).
