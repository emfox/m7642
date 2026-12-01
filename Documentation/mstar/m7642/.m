docs: the vendor command trace from Android -- and every command length we used was wrong

Booting Android turned out to be safe and cheap: adb is on eth0 (wired), so enabling WiFi
and driving wpa_supplicant does not put the connection at risk, and the vendor driver's
dbgLevel accepts per-module levels (echo 0x00:0x1f > /proc/net/wlan/dbgLevel), which makes
it print every MCU command and event:

  nicTxCmd:(INIT TRACE) TX CMD: ID[0x13] SEQ[123] SET[1] LEN[168]

The association burst on the same AP's 5 GHz side, in order: 0x1B/36, 0x11/44, 0x14/36,
0x09/32, 0x17/36, 0xFE/84 (query), 0x12/148, 0x14/36, 0x11/44, 0x1C/56, 0x13/168 twice,
0x5B/72, 0x1D/76, 0x12/148, 0x13/168, 0x07/96 twice, 0x0A/100 twice, 0x5B/72, 0x16/44.

The important part is the lengths: the station record is 168 bytes, not the 136 we sent; the
BSS info is 148, not 116; the WMM/EDCA command is 76, not 44; 0x16 is 44, not 12.  The
command ids and structures in the vendor headers belong to a different SDK generation, which
is very likely why our "vendor parity" commands (0x11/0x12/0x13/0x16/0x1d) had no effect at
all: the firmware was parsing garbage.

Next: recover the real builders from the module the same way mqmFillAcQueParam was recovered
-- find the wlanSendSetQueryCmd call sites whose id and length match (0x13/168, 0x12/148,
0x1D/76, 0x16/44) and read off the field offsets, then send those instead of a guess.

Also recorded: the method is reproducible (adb over eth0, dbgLevel per module, wpa_cli
against /data/vendor/wifi/wpa/sockets), and the raw trace is archived in the build tree.
