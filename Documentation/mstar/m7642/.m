docs: pure-vendor mode (no 0xED TLV at all) kills our TX path, and rates/keys are driver-side

Answering the question "does pure-vendor mode still set rates and keys": yes, both
are driver-side and unaffected -- the log still shows set_rates (WTBL rate table +
RIUCR) and set_key for the PTK (idx 1) and GTK (idx 127), and the four vendor
commands (0x11/0x12/0x16/0x13) are accepted.  Association takes 10 s instead of 5 s,
so the firmware is visibly on a different internal path.

But TX then dies: "mt7663u 1-1:1.2: timed out waiting for pending tx" followed by
wlan0 disappearing.  So our TX queue depends on the 0xED bss/sta records: without
the firmware-side context they create, the firmware stops consuming the queue and
the URBs never complete.

That closes the vendor-parity line: mixed mode runs but no data frame reaches the
air; pure-vendor mode cannot even keep TX alive; and rates/keys are correct in both.
Only an over-the-air capture can add information now.
