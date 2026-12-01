docs: 0x1d is necessary but not sufficient -- timing and WMM set make no further difference

Sent at AUTHORIZE (real layout): submit 33/done 33 -> 39/34, the first completions in a
long time.  Sending it as well at sta_add (the vendor's timing, wmm_early) gives the same
+2, and putting the vif's wmm_idx into byte 41 (so the parameters describe the WMM set the
TXWI actually uses, wmm_idx*4+ac) gives the same +2 again.

So 0x1d is one of the necessary pieces -- without it no data frame ever completed -- but
far from sufficient: five of every seven submitted frames still never come back.

Next suspects: EXT_CMD_ID_AC_QUEUE_CONTROL (0x31), which mt76 never sends and whose send
path is not the MCU extension command helper, and the fc=d000 action/null frame that sits
behind the data frames in the queue.
