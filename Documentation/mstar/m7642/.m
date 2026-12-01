docs: the three real data-path blocks, found and measured

1. The air capture finally shows one of our data frames -- with FromDS=1 and SA=the
   TV, i.e. the AP relayed it.  So broadcast + GTK works and every earlier "never
   reaches the air" conclusion came from the eth0 criterion's blind spot.

2. Data URBs were submitted to an endpoint the firmware never consumes.  q->ep is an
   *index* into dev->usb.out_ep[] (= [4 5 6 7 8 9] here), and the mt7663 branch sets
   it to hw_idx + 1: management (index 5 -> endpoint 9) works, data (index 2 ->
   endpoint 6) never completes.  Because mt76u_tx_status_worker retires entries
   strictly in order, a single missing completion blocks the queue for ever
   (measured: tail frozen at 5 while hw-queued climbed).

3. A diagnostic workaround (unlink_ms, 1500) unlinks a URB that has not completed, so
   the queue moves again (tail 5 -> 12, seven "stuck entry" messages).

With the endpoint that does transmit (index 1 -> endpoint 5) the firmware counts the
attempts (tx failed 4 -> 17) but the AP never ACKs, and the retest of fix_rate
1/2/3, tx_vendor 1/4/8, q0 and retry1 now that frames really go out shows no change
at all -- so descriptor, rate and queue numbering are not the gate.  What is left is
the encrypted-frame layer: GTK broadcast is decrypted by the AP, PTK unicast is not.
