docs: more gates ruled out; data frames are submitted and the firmware never takes them

 o mac80211's non-AQL gate (a wcid is skipped entirely once non_aql_packets reaches 16,
   and the counter only comes down on TX completion) was the best remaining explanation,
   but it reads 0 for wcid 0/1/127.  The counter is now part of m7642_txstat.
 o The TXWI queue index makes no difference at all: baseline (wmm_idx*4+ac), q0 (ac, 0..3)
   and qidx_alt (0x10, the value management uses) all give +3 submitted and +0 completed.
 o Putting the data frames on the management queue and endpoint (new mt76.data_on_psd)
   completes a few of them (+7/+3 once) but most still never come back, broadcast ARP
   included -- so it is not the queue/endpoint pair either.
 o skip_set_pm=0 makes the PM command (0x7ed) time out and mt7615_start fail outright, so
   skip_set_pm=1 has to stay and this firmware does not implement PM_STATE_CTRL.

Net: data frames reach the USB layer and the firmware does not take them, while management
frames on the same path complete 100%.  Everything that can be varied from the host side is
now ruled out; what is left is how this 2023 vendor firmware decides to accept a data frame
for a station, and it already refuses several commands mt76 sends (UNI set, PM).
