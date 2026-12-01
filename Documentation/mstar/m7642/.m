docs: calibration corrects the previous round, and the vendor's per-key MCU command is now sent

Calibration first, because it invalidates last round's headline: comparing the trace's LEN
with the structure sizes we had used gives a constant +32 for all five commands (0x11 12->44,
0x12 116->148, 0x13 136->168, 0x16 12->44, 0x1D 44->76).  So our structures were the right
size after all and nicTxCmd's LEN includes a 32-byte MCU frame prefix.  "Every command
length we sent was wrong" is withdrawn.

The useful thing the trace did reveal: during association the vendor sends
CMD_ID_ADD_REMOVE_KEY (0x07) twice with a 64-byte payload, i.e. the pairwise and the group
key.  struct CMD_802_11_KEY is exactly 64 bytes, and mt76's mt7615 never sends any
key-related MCU command at all -- it only writes the WTBL through the RICR registers.

Implemented m7642_mcu_add_remove_key() (switch mcu_key, on by default) and hooked it into
mt7615_set_key() for both add and remove.  The firmware accepts both commands (ret 0), but
the ping still fails and the neighbour stays INCOMPLETE, so telling the firmware about the
keys is necessary at best, not sufficient.  What is left is the field values themselves --
ucTxKey, ucKeyType, ucAlgorithmId and especially whether a group key's peer address is the
BSSID or a broadcast address.
