# Vendor WTBL dump → bit positions: what the binary actually gives us

Analysis target: `ref/vendor-wifi/wlan_mt76x3_usb.ko` (aarch64, relocatable, not stripped)
Toolchain: `toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-{objdump,nm,readelf}`
Reference dump: `Documentation/mstar/m7642/refs/vendor-wtbl-2g.txt`

---

## 0. Bottom line (read this first)

**The vendor driver does not decode WTBL words.** Its `get_wtbl` dump is produced from a
160-byte structure that the **firmware** fills in response to MCU command `CMD_ID_WLAN_INFO (0xCD)`;
the driver copies that structure verbatim and then prints byte-sized members of it.
Consequently **the WTBL word/bit positions of the printed fields are not present anywhere in this
`.ko`** — there is no `and`/`lsr`/`ubfx` extraction of a WTBL word anywhere near these prints, and
there is no WTBL base constant, WTBL accessor or MCR window poke in the whole module (§3).

What *is* recoverable, and is delivered below:

1. The exact field bookkeeping: which structure byte each printed number comes from, and which
   `PARAM_*` member that byte is (§2). This fixes the *semantics and widths* of the fields
   (`partial_aid` is 16-bit, `BA Enable` is an 8-bit per-TID bitmap, `af` is AMPDU factor, …).
2. Two genuine bit-level extractions the driver does perform (§4): the packed 6-bit-per-TID
   `u4BaWinSize` field and the 8-bit RSSI → dBm conversion.
3. Proof that the vendor never reads the WTBL "ON"/"OFF" windows, plus where those windows are
   (§5) — so a raw-word diff has to be done the way described in §6.
4. A concrete, cheap way to get the true bit positions empirically (§6): the same vendor module
   exposes `get_mcr`, which round-trips arbitrary WF-domain register reads through the firmware,
   so the working station's WTBL words can be dumped and diffed against mt76's.

**Address convention used throughout:** every section of this `.ko` has `sh_addr = 0`, so
`objdump` prints *section-relative* addresses. Two sections matter and they overlap numerically:
`.text` (file 0x40, size 0x19da90) and `.text.unlikely` (file 0xfafd8, size 0xdd00 — it has **no
symbols at all**, hence the `.text.unlikely+0x…` form). Symbols from `nm` are `.text`-relative.
All the dump code lives in `.text.unlikely`.

---

## 1. Evidence chain: which code produces the lines in `vendor-wtbl-2g.txt`

| step | address | evidence |
|---|---|---|
| format strings | `.rodata.str1.8+0x1bb60 … +0x1be18` | `strings -t x` at file 0x133b60–0x133e40: `"\n\nwtbl:\n"`, `"Dump WTBL info of WLAN_IDX\t    = %d"`, `"\tMUAR_Idx\t = %d"`, `"\tKID:%d/RCID:%d/RKV:%d/RV:%d/IKV:%d/WPI_FLAG:%d"`, … exactly the sample's lines |
| literal pool holding their addresses | `.text.unlikely+0xb1f8 … 0xb2c0` | `R_AARCH64_ABS64 .rodata.str1.8+0x1bb60/0x1bb70/0x1bba8/0x1bbd8/…` at 0xb1f8, 0xb208, 0xb218, 0xb228 … |
| **formatter** (`priv_driver_…` dump body) | `.text.unlikely+0xadd8 – 0xb1f4` | 24 × `snprintf` on `x20` (caller's buffer), `x23` = pointer to the info struct; ends `ret` at 0xb1f4 |
| **handler #1** (`priv_driver_get_wtbl_info`) | `.text.unlikely+0xb2c8` | `vmalloc(0xa0)` @0xb3ec; `str w3,[x0]` (idx) @0xb3fc; `kalIoctl(…, wlanoidQueryWlanInfo, len=0xa0)` @0xb444; `bl 0xadd8` (formatter) @0xb4fc — the command name string `priv_driver_get_wtbl_info` is at `.rodata` file 0x10e300 |
| handler #2 (STA-stat variant) | `.text.unlikely+0xb730` | same vmalloc(0xa0) @0xb7e8 and `bl 0xadd8` @0xb808; it uses literal `wlanoidQueryStaStatistics` @0xb528 (`ldr x1,b6e8`) then `kalIoctl` @0xb548, and prints `"\n\nSTA Stat:\n"` (`+0x17ed8` passed to fmt `"%s"` `+0x17ed0` @0xb584) |
| oid → FW command | `wlanoidQueryWlanInfo` = `0x1ccd8`, `wlanQueryWlanInfo` = `0x1cb20` | `mov w1, #0xffffffcd` @0x1cbac (`CMD_ID_WLAN_INFO = 0xCD`, `include/nic_cmd_event.h:607`), `wlanSendSetQueryCmd` @0x1cbb4, callback `nicCmdEventQueryWlanInfo` (literal @0x1ccc8–0x1ccd0) |
| **FW response handling** | `nicCmdEventQueryWlanInfo` = `0x41a98` | **pure `ldp/stp` copy** of the event payload (`x19`) into the query buffer (`x2`), 0x41b04–0x41b90. No masking, no shifts, no WTBL word indexing. |

So: FW parse WTBL words → emits `PARAM_HW_WLAN_INFO` → driver memcpy → driver prints struct bytes.

Cross-check that seals it: `sizeof(struct PARAM_HW_WLAN_INFO)` (`include/wlan_oid.h:2202`) is exactly
**0xa0 = 160**, which is the length passed to `kalIoctl` (0xb440 `mov w3, #0xa0`) *and* the same
0xa0 echoed by `wlanQueryWlanInfo` (0x1cb64 `mov w0, #0xa0`; `*pu4QueryInfoLen = sizeof(...)`).
And every single byte offset used by the formatter matches the header struct layout member-for-member
(§2) — i.e. the structure is byte-oriented, not a 32-word register image.

---

## 2. The table: dump field → structure byte → (WTBL word/bit: not in this binary)

`off` = byte offset into the 160-byte `PARAM_HW_WLAN_INFO` (base register `x23` in the formatter).
All `0x…` in the "how derived" column are `.text.unlikely` addresses except `nm` symbols.
The `member` column is the corresponding field from `include/wlan_oid.h` (headers match the binary
offsets exactly, see the layout directly below the table).

| dump field | WTBL word (0..31) | bit(s) | how I derived it (symbol + instruction address) | confidence |
|---|---|---|---|---|
| `WPI_FLAG:%d` | **not in driver** (FW-decoded) | — | 6th arg of fmt `+0x1bbd8` (loaded 0xaec4): `ldrb w8,[x23,#51]` @0xaeb8, `str w8,[sp]` @0xaec8 → off **0x33** = `PARAM_SEC_CONFIG.fgEvenPN` | high for off/member; **no bit** |
| `wpi_even:%d` | **not in driver** | — | fmt `+0x1bd70` @0xb06c; `ldrb w3,[x23,#51]` @0xb068 → **same byte 0x33 as `WPI_FLAG`** | high |
| `RV:%d` | **not in driver** | — | 4th arg of KID line: `ldrb w6,[x23,#45]` @0xaea8 → off **0x2D** `PARAM_SEC_CONFIG.fgRV` | high |
| `RKV:%d` | **not in driver** | — | `ldrb w5,[x23,#47]` @0xaeb0 → off **0x2F** `fgRKV` | high |
| `IKV:%d` | **not in driver** | — | `ldrb w7,[x23,#46]` @0xaea4 → off **0x2E** `fgIKV` | high |
| `KID:%d` | **not in driver** | — | `ldrb w3,[x23,#52]` @0xaec0 → off **0x34** `PARAM_SEC_CONFIG.ucKeyID` | high |
| `RCID:%d` | **not in driver** | — | `ldrb w4,[x23,#48]` @0xaebc → off **0x30** `fgRCID` | high |
| `rc_a1/rc_a2` | **not in driver** | — | fmt `+0x1bbc0` @0xae90; `ldrb w3,[x23,#49]` @0xae88, `ldrb w4,[x23,#50]` @0xae84 → off 0x31 `fgRCA1`, 0x32 `fgRCA2` | high |
| `MUAR_Idx = %d` | **not in driver** | — | fmt `+0x1bba8` @0xae6c; `ldrb w3,[x23,#53]` @0xae68 → off **0x35** `PARAM_SEC_CONFIG.ucMUARIdx` | high |
| `QoS Enable:%d` | **not in driver** | — | fmt `+0x1bd20` @0xafe8; `ldrb w3,[x23,#32]` @0xafe4 → off **0x20** `PARAM_TX_CONFIG.fgIsQoS` | high |
| `BA Enable:0x%x` | **not in driver** | — (u8 bitmap, **not** a 32-bit mask) | fmt `+0x1bcf8` @0xafd0; `ldrb w3,[x23,#108]` @0xafc4 → off **0x6C** `PARAM_PEER_BA_CONFIG.ucBaEn`; 0x81 ⇒ bit0(TID0)+bit7(TID7) | high |
| `BAFail Enable:%d` | **not in driver** | — | `ldrb w4,[x23,#21]` @0xafc8 → off **0x15** `PARAM_TX_CONFIG.fgBAFEn` | high |
| `partial_aid:%d` | **not in driver** | — | fmt `+0x1bd58` @0xb050; **`ldrh w3,[x23,#14]` @0xb04c** → off **0x0E** `u2PartialAID` (16-bit) | high |
| `AAD_OM/CipherSuit:%d/%d` | **not in driver** | — | fmt `+0x1bd80`; `ldrb w3,[x23,#12]` @0xb088 (AAD_OM → off **0x0C** `fgAADOM`), `ldrb w4,[x23,#54]` @0xb084 (CipherSuit → off **0x36** `ucCipherSuit`). Printed with **`scnprintf`** @0xb098, not `snprintf` | high |
| `cipher_suit:%d` | **not in driver** | — | fmt `+0x1bdc8` @0xb0e4; `ldrb w3,[x23,#54]` @0xb0e0 → off **0x36** (same byte as `CipherSuit`) | high |
| `af:%d` | **not in driver** | — | fmt `+0x1bda0` @0xb0a8; `ldrb w3,[x23,#130]` @0xb0a4 → off **0x82** `PARAM_PEER_CAP.ucAmpduFactor` | high |
| `ToDS:%d` | **not in driver** | — | fmt `+0x1bdf0` @0xb11c; `ldrb w3,[x23,#34]` @0xb118 → off **0x22** `fgIsToDS` | high |
| `FromDS:%d` | **not in driver** | — | fmt `+0x1bde0` @0xb100; `ldrb w3,[x23,#33]` @0xb0fc → off **0x21** `fgIsFromDS` | high |
| `HT` / `VHT` | **not in driver** | — | fmt `+0x1bc38` @0xaf34; `ldrb w3,[x23,#18]` @0xaf2c → off **0x12** `fgIsHT`; `ldrb w4,[x23,#19]` @0xaf28 → off **0x13** `fgIsVHT` | high |
| `HT-LDPC` / `VHT-LDPC` | **not in driver** | — | `ldrb w5,[x23,#31]` @0xaf20 → off **0x1F** `fgLDPC`; `ldrb w6,[x23,#42]` @0xaf18 → off **0x2A** `fgVhtLDPC` | high |
| `DYN_BW` | **not in driver** | — | `ldrb w7,[x23,#35]` @0xaf14 → off **0x23** `fgDynBw` | high |
| `MMSS` | **not in driver** | — | `ldrb w8,[x23,#129]` @0xaf30, `str w8,[sp]` @0xaf38 → off **0x81** `ucMMSS` | high |
| `FCAP` | **not in driver** | — | fmt `+0x1bc70` @0xaf6c; `ldrb w3,[x23,#123]` @0xaf64 → off **0x7B** `ucFrequencyCapability` | high |
| `CBRN` | **not in driver** | — | `ldrb w8,[x23,#122]` @0xaf48 → off **0x7A** `ucChangeBWAfterRateN` | high |
| `G2/G4/G8/G16` | **not in driver** | — | `ldrb w4,[x23,#125]` @0xaf60, `[#126]` @0xaf5c, `[#127]` @0xaf54, `[#128]` @0xaf4c → off 0x7D/0x7E/0x7F/0x80 | high |
| `RSSI = %d %d %d %d` | **not in driver** | — (each is an 8-bit value, see §4) | fmt `+0x1be00` @0xb19c; `ldrb w2,[x23,#132]` @0xb130, `[#133]` @0xb154, `[#134]` @0xb16c, `[#135]` @0xb184 → off **0x84–0x87** `ucRxRcpi0..3` | high |
| `sw/DIS_RHTR:%d/%d` | **not in driver** | — | fmt `+0x1bc20` @0xaf04; `ldrb w3,[x23,#10]` @0xaef8, `ldrb w4,[x23,#11]` @0xaef4 → off 0x0A `fgSW`, 0x0B `fgDisRxHdrTran` | high |
| `HT-TxBF/VHT-TxBF/PFMU_IDX` | **not in driver** | — | fmt `+0x1bca0` @0xaf9c; `[#16]`@0xaf94 tibf, `[#17]`@0xaf90 tebf, `[#40]`@0xaf88, `[#41]`@0xaf8c, `[#13]`@0xaf7c PFMU | high |
| `GID_SU:NA`, `SPE_IDX=NA` | — | — | constant strings `+0x1bc10` @0xaed8, `+0x1bce8` @0xafa8 — no data byte is read at all | high |
| `Dump WTBL info of WLAN_IDX`, `Addr=` | — | — | `ldr w3,[x25],#4` @0xae34 (u32 off 0x00 = `u4Index`), then `x3 = x25` = `&struct[4]` (6-byte MAC, `aucPA[6]`) @0xae4c–0xae5c | high |
| `BA WinSize: TID 0 - %d, TID 1 - %d` ×4 | **not in driver** (but the *packing* is decoded in-driver) | in-struct bits: TID0 `[2:0]`, TID1 `[5:3]`, … TID7 `[23:21]` of the u32 at off 0x70 | `ldr w0,[x23,#112]` @0xb00c; loop @0xb00c–0xb044: `lsr w3,w0,w24` + `and w3,#7`, `add w4,w24,#3` / `lsr` / `and w4,#7`, `add w24,w24,#6`, 4 iterations | high (for the struct-level packing) |

Layout confirmation (`include/wlan_oid.h:2202` `PARAM_HW_WLAN_INFO`, all offsets reproduced by the
binary loads above; total 0xA0):

```
0x00 u32 u4Index                0x58 PARAM_PEER_RATE_INFO (20B: cnt/rateidx + u16 au2RateCode[8] @0x5C)
0x04 PARAM_TX_CONFIG   (40B)    0x6C PARAM_PEER_BA_CONFIG  (ucBaEn@0x6C, u4BaWinSize@0x70)
0x2C PARAM_SEC_CONFIG  (12B)    0x74 PARAM_PEER_CAP        (0x74 ant-id, …, ucAmpduFactor@0x82)
0x38 PARAM_KEY_CONFIG  (32B =    0x84 PARAM_PEER_RX_COUNTER_ALL (ucRxRcpi0..3 @0x84..0x87)
     the pairwise key material)  0x90 PARAM_PEER_TX_COUNTER_ALL (16B)  ⇒ total 0xA0
```

Two vendor quirks fall out of the table and are worth remembering:

* **`WPI_FLAG` is printed from `fgEvenPN` (0x33), not from `fgWPIFlag` (0x2C)** — `fgWPIFlag` is
  never printed by this dump. So in the sample, `WPI_FLAG:1` and `wpi_even:1` are the *same byte*,
  and it is the even-PN / WPI-flag piggyback bit, not a separate "WPI configured" flag.
* `CipherSuit` and `cipher_suit` are likewise the same byte (0x36), and `AAD_OM` lives in the TX
  config block (0x0C) rather than next to the cipher.

---

## 3. Why there are no WTBL bit positions in this module (negative results, with evidence)

1. **No WTBL base address exists in the `.ko`.** Byte scan of the whole file plus a search of the
   full disassembly for the MT7663 WTBL windows (`0x820E0000`, `0x820F0000`, `0x820E`, `0x820F`,
   `0x820F9000`, `0x820F9800`): **0 hits each**. Any driver that touched WTBL would have to
   materialise at least one of these.
2. **No WTBL accessor exists.** `nm` on the whole module for `wtbl`/`Wtbl` (case-insensitive) gives
   exactly three symbols, all software-table related:
   * `secPrivacyDumpWTBL` @0xbab5c, `secCheckWTBLAssign` @0xbac58, `secHandleNoWtbl` @0xbb768.
   `secPrivacyDumpWTBL` walks `prAdapter->rWifiVar.arWtbl` (base `prAdapter+0xa6368`,
   32 entries, **stride 0xb = 11 bytes** = `struct WLAN_TABLE {ucUsed,ucBssIndex,ucKeyId,
   ucPairwise,aucMacAddr[6],ucStaIndex}`, `include/nic/adapter.h:732`; loop @0xbabac–0xbabcc,
   `add x19,x19,#0xb` @0xbabc0). That 11-byte stride is a *host shadow*, not the HW table stride.
3. **The oid layer forwards the whole job to the firmware.** See §1: `CMD_ID_WLAN_INFO = 0xCD`
   request is just `{u32 wlan_idx}` (`str w3,[x0]` @0xb3fc), the response is the 0xa0-byte
   `PARAM_HW_WLAN_INFO`, and `nicCmdEventQueryWlanInfo` (@0x41a98) copies it with `ldp/stp` only.
4. For completeness: the module's only other register-level primitives are the *generic* ones —
   `nicWriteMcr` @0x270c0, `wlanoidQueryMcrRead` @0x180a8, `priv_driver_set_mcr` @0x5d6e8,
   `priv_driver_set_drv_mcr` @0x5f370 (MCR/`CMD_ID_ACCESS_REG`), `nicReadMcr`-equivalent via FW.
   Useful, but they carry no WTBL knowledge.

So `wlan_mt76x3_usb.ko` cannot be mined for the `W0..W31` bit layout: on this chip generation the
WTBL is owned by the N9 firmware. (No `mt663*_n9*.bin` / `mt7663*.bin` firmware image exists in
`m7642-build/ref` or the kernel tree, so the FW-side decoder is not available for static analysis
either — checked with `find`.)

---

## 4. The bit-level extractions the driver *does* perform

Both are inside the formatter and are genuine mask/shift evidence:

1. **`u4BaWinSize` (struct 0x70) = 4 × 6-bit groups, 2 TIDs per group** — `.text.unlikely+0xb00c`:

```
0xb00c  ldr  w0,[x23,#112]        ; u4BaWinSize
0xb01c  lsr  w3,w0,w24            ; TID n   (w24 = 0,6,12,18)
0xb028  and  w3,w3,#0x7
0xb010  add  w4,w24,#0x3
0xb020  lsr  w4,w0,w4             ; TID n+1
0xb024  and  w4,w4,#0x7
0xb034  add  w24,w24,#0x6
0xb040  cmp  w24,#0x18 ; b.ne     ; 4 groups ⇒ 24 bits used
```
⇒ TID0 = bits[2:0], TID1 = [5:3], TID2 = [8:6], TID3 = [11:9], TID4 = [14:12],
TID5 = [17:15], TID6 = [20:18], TID7 = [23:21] **of the FW-reported word**, 3-bit field =
`winsize >> 4` semantics applied by the hardware, not by the driver.

2. **RSSI byte → dBm** — `.text.unlikely+0xb130…0xb198` (same code duplicated for the four bytes):

```
0xb130  ldrb w2,[x23,#132]
0xb138  mov  w3,#0x0
0xb140  cmp  w2,#0xdc
0xb148  b.hi 0xb154        ; raw > 220  ⇒ print 0
0xb14c  asr  w2,w2,#1
0xb150  sub  w3,w2,#0x6e   ; (raw>>1) - 110
```
⇒ the WTBL RSSI/RCPI field is an 8-bit value with `dBm = (v>>1) - 110`, i.e. `v = 2*(dBm+110)`;
any byte `> 0xDC` is printed as `0` ("not measured"). The sample's `-32 -28 0 0` therefore
corresponds to raw bytes `0x9C (156→-32)`, `0xA4 (164→-28)`, and two bytes `≥ 0xDD` (printed 0) —
i.e. the field is **RCPI-style (unsigned, 0.5 dB steps, +110 offset), not signed dBm**.
Careful: a raw `0x00` would print `-110`, not `0`.

---

## 5. WTBL "ON"/"OFF" windows and the per-entry stride — as far as the vendor goes

* The vendor **does not read either window** (§3), so it defines neither. It addresses entries by
  `WLAN_IDX` only (0..31: `WTBL_SIZE 32`, `include/mgmt/privacy.h:121`, `common/wlan_lib.c:382`,
  and the 32-entry `arWtbl[WTBL_SIZE]` shadow). The dump request is 4 bytes of index; no address
  arithmetic of any kind is passed down.
* Where the windows *are*, for reference (from the vendor package's own bus-mapping tables, not from
  code that uses them):
  * `0x820E0000` — `WF_LMAC_TOP (WF_WTBL)`, 64 KiB: `chips/mt7663/mt7663.c:130`
    (`{0x820E0000, 0x00030000, 0x00010000}` — chip addr → bus 0x30000). Note mt76's USB map uses
    *exactly* this value for `MT_WTBL_BASE_ADDR` (`mt7615/usb_sdio.c:28`).
  * `0x820F9000` — `WF_WTBLON`, and `0x820F9800` — `WF_WTBLOFF`: `chips/mt7668/mt7668.c:104-105`;
    identical to mt76's `MT_WTBL_BASE_ON = 0x820f9000` / `MT_WTBL_BASE_OFF = 0x820f9800`
    (`mt7615/usb_sdio.c:36-37`). `0x820F0000` is plain `WF_LMAC_TOP` (`mt7663.c:129`).
* Stride: mt76's `MT_WTBL_ENTRY_SIZE = 256` (`mt7615/regs.h:412`, used as
  `addr = MT_WTBL_BASE(dev) + wcid * 256`, `mt7615/mac.h:322`) is a **byte** stride, so the
  word-address stride is 0x100 bytes = 64 words/entry slot — the vendor `.ko` knows nothing about
  this, and `get_wtbl` never exposes an address, so this cannot be cross-checked from the binary.

---

## 6. How to actually get the bits (recommended next step)

Since the FW owns WTBL, *measure* the difference instead of reverse-engineering the layout:

1. **Dump raw WTBL words from the working (vendor) station.** The same module registers
   `priv_driver_get_mcr` (name string at `.rodata` file 0x10e828; CLI alias `get_mcr` at 0x10d53f)
   → `wlanoidQueryMcrRead` (`0x180a8`). For any address with a non-zero upper half it forwards
   `{u4Addr, u4Data}` through `CMD_ID_ACCESS_REG` to the FW (`common/wlan_oid.c:6788-6803`), which
   reads the WF domain for us. i.e. on the vendor driver:

   ```
   iwpriv wlan0 driver "get_mcr 0x820e0000"        # word 0 of WTBL entry 0
   iwpriv wlan0 driver "get_mcr 0x820e0100"        # + 0x100 => next entry slot (see §5 stride)
   ```
   (repeat +4 per word; compare with the index the dump printed for `WLAN_IDX`).
2. **Dump the same words under mt76** (which does own WTBL directly) and diff word-by-word.
   The differing bits are exactly the unknown fields; the sample gives you the expected *values*
   (`KID 0 / RCID 1 / RKV 1 / RV 1 / IKV 0 / WPI 1`, `MUAR 1`, `BA 0x81`, `ToDS 1`, `af 3`,
   `CipherSuit 4`, `partial_aid 0`, `HT 1`, `HT-LDPC 1`, `FCAP 1`, `CBRN 5`), so each differing
   bit can be labelled unambiguously from just two dumps.
   Note the field widths from §2 so you interpret the diff correctly: `partial_aid` is **16 bits**,
   `BA Enable` is an **8-bit** per-TID bitmap, `af`/`MMSS`/`FCAP`/`CBRN`/`G2..G16` are 1-byte
   quantities, `MUAR_Idx`/`KID`/`RCID`/`RKV`/`RV`/`IKV`/`WPI`/`CipherSuit` are 1-byte quantities.
3. Only after that label them into `mt7615/regs.h`. Existing local guesses
   (`mt7615/main.c:86` `wtbl_valid_bits` param, `mac.c:1295-1297`: "RV = BIT(25), WPI_FLAG = BIT(28)"
   of W0) cannot be confirmed or refuted from this module — there is no code path in it that
   encodes either field.

---

## 7. Caveats / not covered

* Everything above is static; the FW-side parser is unavailable (no FW image in the tree), so
  *no* claim about `W0..W31` bit positions is made here — deliberately, and with the negative
  evidence in §3 rather than a guess.
* `.text.unlikely` carries no symbols in this build, so the formatter/handlers are identified by
  their literal pools, their callers (`wlanoidQueryWlanInfo`, `kalIoctl`), and by the
  `priv_driver_get_wtbl_info` command-name string; the handler addresses given are section-relative
  and reproducible with `aarch64-buildroot-linux-gnu-objdump -dr wlan_mt76x3_usb.ko` (see the
  `Disassembly of section .text.unlikely:` block, which starts at file offset 0xfafd8).
* The `mik.ko` / `utpa2k.ko` modules in `ref/hal-dumps/` were checked too: no `wtbl`, `muar` or
  `ricr` symbols.
