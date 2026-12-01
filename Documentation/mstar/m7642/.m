docs: the real 0x1d layout from the disassembly, and the first completion in days

mqmFillAcQueParam (0x38ce4) fills one ten-byte record per access category into
BSS_INFO+0xfc+ac*10 as {cwmax, cwmin, txop, aifsn, rsv, acm} and
mqmUpdateEdcaParameters (0x38d70) loops ac = 0..3 in WMM ACI order (BE, BK, VI, VO),
so the guesswork about the 44-byte payload is over: the layout is now read out of the
vendor binary, together with the fact that byte 40 is the BSS index.

Sending 0x1d built that way is the first change in a long time that moves the needle:
with one unicast frame the counters go from submit 33 / done 33 to submit 39 / done 34,
where every previous configuration gave +0 completions.

The submit log is now readable too (the 802.11 header sits at +68): the frames that stay
queued are the unicast ICMP frames and a Null data frame (fc=d000) that mac80211 sends
after association.  The null frame is last in the sequence, so it is not what blocks the
head -- but it does show the firmware will not recycle even that.
