docs: the last host-side variants are ruled out, including the vendor USB descriptor layout

 o data_on_psd + qidx_alt + force_wcid=127 together completed two frames once and then
   eight-submitted/one-completed on the repeat, so no stable improvement.
 o Clearing the station key (w0 and w2 for wcid 1) changes nothing: +4 submitted, none
   completed.
 o The vendor's USB layout, [4-byte HIF header with u2TxByteCount][TXD at +4][payload],
   taken from our own reverse-engineering report, was implemented as mt7663_usb_sdio_common
   .hif4 and measured: +4 submitted, none completed (the old 64-byte layout gives +6/+2).
   So it is not the descriptor layout either.
 o skip_set_pm=0 makes PM (0x7ed) time out and the interface fail to start, so this firmware
   does not implement PM_STATE_CTRL.
 o Turning on firmware logging (fw_debug=1) produces no firmware output at all.

State at the end of the round: data frames reach the USB layer and the firmware never takes
them, while management frames on the same path complete every time.  Everything reachable
from the host has now been varied and ruled out.  The vendor N9 from 2023-04 answers neither
the UNI command set nor PM_STATE_CTRL, and the stock firmware cannot be loaded because its
ROM patch does not match this chip's ROM, so both "align the protocol" routes are closed.
