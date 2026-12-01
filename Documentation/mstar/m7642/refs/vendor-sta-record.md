# Vendor `CMD_UPDATE_STA_RECORD` (cmd 0x13) — byte-level reconstruction

Target: `ref/vendor-wifi/wlan_mt76x3_usb.ko` (aarch64 relocatable, not stripped, no DWARF).
Toolchain: `toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-{objdump,nm,readelf}`.
Headers: `ref/vendor-wifi/pkg/unpacked/CJzchbII…/MT7663_AARCH/wlan_driver_f06ba7a_original/include/`
(`nic_cmd_event.h` = command/struct definitions, `mgmt/cnm_mem.h` = `struct STA_RECORD`,
`nic/adapter.h:745` = `struct WIFI_VAR`, `nic/wlan_def.h` = PHY/STA-type/state enums).

All addresses are link-time `.text` offsets (`sh_addr = 0` for every section, so they are also
section-relative). Everything below is from instructions or header lines; guesses are labelled
**GUESS**.

---

## 0. Bottom line first — there are two different STA-record paths, and mt76 uses the other one

| | vendor production path | vendor "TLV" path | upstream mt76 today |
|---|---|---|---|
| MCU command | `CMD_ID_UPDATE_STA_RECORD` = **0x13** | `CMD_ID_LAYER_0_EXT_MAGIC_NUM` 0xED + ExtCID **0x25** (`EXT_CMD_ID_STAREC_UPDATE`) | `MCU_EXT_CMD(STA_REC_UPDATE)` = 0xED/0x25 |
| payload | **flat 136-byte `struct CMD_UPDATE_STA_RECORD`** (`nic_cmd_event.h:2565`) | `CMD_STAREC_UPDATE` hdr (8 B, `nic_cmd_event.h:1864`) + TLVs | `sta_req_hdr` + TLVs |
| builder | **`cnmStaSendUpdateCmd` @0xb7eb4** | `wlanoidStaRecUpdate` @0x14778 | `mt76_connac_mcu_sta_cmd()` |
| reachable from | `cnmStaRecAlloc` @0xb8610, `cnmStaRecChangeState` @0xb8c04, `rlmProcessHtAction` @0xbe9c8/0xbea7c, `rlmGetVhtOpBwByBssOpBw` @0xc0a0c/0xc0a68/0xc0b74, `rlmProcessVhtAction` @0xc1b30 | **only** `StaRecCmmUpdate` @0x817a8 ← `Set_StaRecCmmUpdate` @0x6bc30 (an `iwpriv` `sscanf` handler, `R_AARCH64_CALL26` at 0x6bcf0; table entry at `.text.unlikely+0x7865c`) | `mt7615_mcu_add_sta` → `__mt7615_mcu_add_sta` → `mt76_connac_mcu_sta_cmd` |
| when | at STA alloc, at **every** STA state change, and on every HT/VHT op-mode change | never in normal operation | once, at `sta_add` |

`cnmStaSendUpdateCmd` is the only sender of cmd id 0x13 in the whole module: of the 144 call
sites of `wlanSendSetQueryCmd`, exactly one passes `ucCID = 0x13` (`0xb7f18…0xb81b8`, call at
`0xb81b8`; `mov w1, #0x13` @`0xb81a4`).

Two more facts that matter:
* `sizeof(struct STA_RECORD)` = **0x5f0** (`cnmDumpStaRec` @0xb8784: `mov x21,#0x5f0; mul x21,x0,x21`),
  and `aprStaRec[]` starts at `prAdapter + 0x510` (`add x0,x21,#0x510` @0xb878c).
* The vendor's own TLV tag enum for this chip stops at **6**:
  `enum EXT_ENUM_STAREC_TAG_HANDLE { STA_REC_BASIC=0, RA, RA_COMMON_INFO, RA_UPDATE, BF, MAUNAL_ASSOC, BA=6 }`
  (`wlan_oid.h:932`). There is **no** `STA_REC_HT/PHY/STATE/UAPSD` tag in the vendor's interface
  for this part — see §4.1.

---

## 1. `struct CMD_UPDATE_STA_RECORD` as the vendor sees it (136 bytes, cmd 0x13)

Layout: compiled from `nic_cmd_event.h:2565` with host gcc (`sizeof` = 136 = 0x88, matching the
`mov w2,#0x88` / `mov w7,#0x88` in the builder at 0xb7f18 and 0xb8190). Independently
cross-checked: the builder reads source fields at `STA_RECORD` offsets (`ucIndex`@16,
`ucWlanIndex`@17, `fgIsInUse`@18, `aucMacAddr`@19 … `ucRCPI`@117, `fgIsQoS`@708, …) which the
header layout + 4-byte alignment reproduce exactly, and `cnmDumpStaRec` confirms
`fgIsInUse@0x12`, `ucWlanIndex@0x11`, `ucMcsSet@64`, `fgSupMcs32@65`, `u2HtCapInfo@84`,
`u2HtExtendedCap@88`, `ucRCPI@117`.

The whole 136-byte buffer is zeroed before any field is written: `stp xzr,xzr,[x0,#0..112]` +
`str xzr,[x0,#128]` @0xb7f30–0xb7f50. **Every field not listed below is 0 on the wire.**

"src" = where the builder gets it (`ldr…[x20,…]` with `x20 = prStaRec`); "value" = what goes out
for a 2.4 GHz HT20 1-SS WPA2-PSK/CCMP associated QoS station.

| off | sz | field | src in `prStaRec` / other | value @ scenario | instr |
|---|---|---|---|---|---|
| 0 | 1 | `ucStaIndex` | `+16 ucIndex` | 0…26 (slot, `CFG_STA_REC_NUM`=27, `wlan_def.h:196`) | `ldrb w0,[x20,#16]`→`strb [x19]` @0xb7f68 |
| 1 | 1 | `ucStaType` | `+36 eStaType` (low byte of u32) | **0x41** = `STA_TYPE_LEGACY_AP` (BIT6\|BIT0, `wlan_def.h:967/1002`; the "peer is an AP" special case is tested as `cmp w0,#0x41` @0xafe4c) | `ldr w0,[x20,#36]`→`strb [x19,#1]` @0xb7f74 |
| 2 | 6 | `aucMacAddr` | `+19 aucMacAddr` (4 B from +19, then 4 B from +21) | the AP's BSSID | `ldur w0,[x20,#19]`→`str [x19,#2]` @0xb7f7c; `ldur w0,[x20,#21]`→`str [x19,#4]` @0xb7f84 |
| 8 | 2 | `u2AssocId` | `+52 u2AssocId` | AID from the (Re)Assoc Resp, 1…2007 (0 until the join completes: `strh wzr,[x1,#52]` @0xb91a0 is the pre-join value) | `ldrh w0,[x20,#52]`→`strh [x19,#8]` @0xb7f8c |
| 10 | 2 | `u2ListenInterval` | `+54 u2ListenInterval` | our own listen interval (from the join request) | `ldrh w0,[x20,#54]`→`strh [x19,#10]` @0xb7f94 |
| 12 | 1 | `ucBssIndex` | `+40 ucBssIndex` | index of the AIS BSS (usually 0) | `ldrb w0,[x20,#40]`→`strb [x19,#12]` @0xb7f9c |
| 13 | 1 | `ucDesiredPhyTypeSet` | `+44 ucDesiredPhyTypeSet` | **0x13** = `HR_DSSS\|ERP\|HT` (BIT0\|BIT1\|BIT4); set as `ucPhyTypeSet & prWifiVar->ucAvailablePhyTypeSet` @0xafe68–0xafe74 | `ldrb w0,[x20,#44]`→`strb [x19,#13]` @0xb7fa4 |
| 14 | 2 | `u2DesiredNonHTRateSet` | `+56 u2DesiredNonHTRateSet` | AP operational rate set & our available set (`strh` @0xb016c: `ldrh [x19,#58] & [prAdapter+0x2e000+2754]`) | `ldrh w0,[x20,#56]`→`strh [x19,#14]` @0xb7fac |
| 16 | 2 | `u2BSSBasicRateSet` | `+60 u2BSSBasicRateSet` | AP's basic rate set (from the beacon/probe-resp rate IEs) | `ldrh w0,[x20,#60]`→`strh [x19,#16]` @0xb7fb4 |
| 18 | 1 | `ucIsQoS` | `+708 fgIsQoS` | **1** (WMM AP; set from the WMM param IE of the assoc rsp: `strb w0,[x21,#708]` @0x38be0) | `ldrb w0,[x20,#708]`→`strb [x19,#18]` @0xb8008 |
| 19 | 1 | `ucIsUapsdSupported` | `+710 fgIsUapsdSupported` | 0 or 1 from the AP's WMM-info U-APSD bit (`strb w0,[x21,#710]` @0x38bf8) | `ldrb w0,[x20,#710]`→`strb [x19,#19]` @0xb8010 |
| 20 | 1 | `ucStaState` | `+41 ucStaState` | **2** = `STA_STATE_3` = *"Accept Class 1, 2 & 3 frames"* (`mac.h:337–343`: `STA_STATE_1`=0 "Class 1 only", `_2`=1 "Class 1&2", `_3`=2) → i.e. **"data frames may be sent/received for this STA"** | `ldrb w0,[x20,#41]`→`strb [x19,#20]` @0xb8018 |
| 21 | 1 | `ucMcsSet` | `+64 ucMcsSet` | HT RxMCS bitmask byte 0 = **0xff** for 1 SS (field comment "MCS0~7 rate set of peer BSS") | `ldrb w0,[x20,#64]`→`strb [x19,#21]` @0xb7fbc |
| 22 | 1 | `ucSupMcs32` | `+65 fgSupMcs32` | `bitmask[4] & 1` (MCS32) — 0/1 | `ldrb w0,[x20,#65]`→`strb [x19,#22]` @0xb7fc4 |
| 23 | 1 | `aucReserved1` | — | 0 | (memset) |
| 24 | 10 | `aucRxMcsBitmask` | `+66..+75` | the AP's 10-byte HT RxMCS bitmask: `ff 00 00 00 00 00 00 00 00 00` | `ldur x0,[x20,#66]`→`str [x19,#24]` @0xb7fd4; `ldrh w0,[x20,#74]`→`strh [x19,#32]` @0xb7fdc |
| 34 | 2 | `u2RxHighestSupportedRate` | `+76` | 0 for HT (the HT-cap "highest supported rate" field does not exist in 11n) | `ldrh w0,[x20,#76]`→`strh [x19,#34]` @0xb7fe4 |
| 36 | 4 | `u4TxRateInfo` | `+80` | 0 — **no writer found** (see §5) | `ldr w0,[x20,#80]`→`str [x19,#36]` @0xb7fec |
| 40 | 2 | `u2HtCapInfo` | `+84` | AP's HT Capability Info (16-bit, little-endian as received) | `ldrh w0,[x20,#84]`→`strh [x19,#40]` @0xb7ff4 |
| 42 | 2 | `u2HtExtendedCap` | `+88` | AP's HT Extended Capabilities | `ldrh w0,[x20,#88]`→`strh [x19,#42]` @0xb8028 |
| 44 | 4 | `u4TxBeamformingCap` | `+92` | AP's TxBF capability word (0 if absent) | `ldr w0,[x20,#92]`→`str [x19,#44]` @0xb8030 |
| 48 | 1 | `ucAmpduParam` | `+86` | AP's A-MPDU Parameters (max factor[1:0], min density[3:2]) | `ldrb w0,[x20,#86]`→`strb [x19,#48]` @0xb8020 |
| 49 | 1 | `ucAselCap` | `+96` | AP's ASEL capability (0 normally) | `ldrb w0,[x20,#96]`→`strb [x19,#49]` @0xb8038 |
| 50 | 1 | `ucRCPI` | `+117 ucRCPI` | peer RCPI (0 if not measured; the QA injector uses 120) | `ldrb w0,[x20,#117]`→`strb [x19,#50]` @0xb8040 |
| 51 | 1 | `ucNeedResp` | argument #4 `fgNeedResp` | **0** (all five call sites pass 0) | `strb w23,[x19,#51]` @0xb7ffc |
| 52 | 1 | `ucUapsdAc` | `(staRec+244 << 4) \| staRec+245` | 0 (AP advertises no U-APSD) — b7..4 = `ucBmpDeliveryAC`, b3..0 = `ucBmpTriggerAC` | `ldrb w0,[x20,#244]`, `[x20,#245]`, `orr w0,w1,w0,lsl#4`→`strb [x19,#52]` @0xb8078–0xb8084 |
| 53 | 1 | `ucUapsdSp` | `+246 ucUapsdSp` | 0 | `ldrb w0,[x20,#246]`→`strb [x19,#53]` @0xb8088 |
| 54 | 1 | `ucWlanIndex` | `+17 ucWlanIndex` | the WTBL index the driver assigned (0…31) | `ldrb w4,[x20,#17]`→`strb [x19,#54]` @0xb8094 |
| 55 | 1 | `ucBMCWlanIndex` | **constant** | **0xFF** | `mov w0,#0xffffffff`→`strb [x19,#55]` @0xb8090/0xb809c |
| 56 | 4 | `u4VhtCapInfo` | `+100` | 0 (2.4 GHz, no VHT) | `ldr w0,[x20,#100]`→`str [x19,#56]` @0xb8048 |
| 60 | 2 | `u2VhtRxMcsMap` | `+104` | 0 | @0xb8050 |
| 62 | 2 | `u2VhtRxHighestSupportedDataRate` | `+106` | 0 | @0xb8058 |
| 64 | 2 | `u2VhtTxMcsMap` | `+108` | 0 | @0xb8060 |
| 66 | 2 | `u2VhtTxHighestSupportedDataRate` | `+110` | 0 | @0xb8068 |
| 68 | 1 | `ucRtsPolicy` | **derived from `prWifiVar`** (see below) | **3** = "Legacy" (defaults) | 0xb815c–0xb8174 / 0xb82c8–0xb82ec |
| 69 | 1 | `ucVhtOpMode` | `+112 ucVhtOpMode` | 0 | `ldrb w0,[x20,#112]`→`strb [x19,#69]` @0xb8070 |
| 70 | 1 | `ucTrafficDataType` | `+1232` (0 auto/1 data/2 video/3 voice) | 0 | @0xb80a0 |
| 71 | 1 | `ucTxGfMode` | `+1233` | 0 | @0xb80a8 |
| 72 | 1 | `ucTxSgiMode` | `+1234` | 0 | @0xb80b0 |
| 73 | 1 | `ucTxStbcMode` | `+1235` | 0 | @0xb80b8 |
| 74 | 2 | `u2HwDefaultFixedRateCode` | `+48` (`nicTxUpdateStaRecDefaultRate` @0x2dc68) | **0** for a b/g/n AP whose lowest basic rate is 1 M (else 0x4b = OFDM 6 M, 0x80 = HT MCS0) | `ldrh w0,[x20,#48]`→`strh [x19,#74]` @0xb7fcc |
| 76 | 1 | `ucTxAmpdu` | `prWifiVar->ucAmpduTx` (`rWifiVar+0xCD8`) | **1** (config default) | `ldrb w0,[x22,#1848]`→`strb [x19,#76]` @0xb80f4 |
| 77 | 1 | `ucRxAmpdu` | `prWifiVar->ucAmpduRx` (`+0xCD9`) | **1** | @0xb80fc |
| 78 | 2 | — | padding (u4 fields are 4-aligned) | 0 | — |
| 80 | 4 | `u4FixedPhyRate` | `+1236` | 0 | @0xb80c0 |
| 84 | 2 | `u2MaxLinkSpeed` | `+1240` (0.5 Mbps units) | 0 | @0xb80c8 |
| 86 | 2 | `u2MinLinkSpeed` | `+1242` | 0 | @0xb80d0 |
| 88 | 4 | `u4Flags` | `+1244`, plus **bit4** conditionally | `+0x10` iff `rWifiVar+0x10F0 ∈{1,2}` **and** `+0x10FC ∈{1,2}` (config "MtkOui"=1, "Probe256QAM"=0 ⇒ **0**) | `ldr w1,[x20,#1244]`→`str [x19,#88]` @0xb80d8; `orr w1,w1,#0x10` @0xb82bc |
| 92 | 1 | `ucTxBaSize` | `prWifiVar->ucTxBaSize` (`+0xD14`) | **0x40** | @0xb8144 |
| 93 | 1 | `ucRxBaSize` | VHT peer (`phyTypeSet` bit5 = `PHY_TYPE_BIT_VHT`) ⇒ `prWifiVar->ucRxVhtBaSize` (`+0xD16`); otherwise `ucRxHtBaSize` (`+0xD15`) | **0x40** (an HT-only peer takes the `+0xD15` branch; both are 0x40) | `ldrb w0,[x22,#1910]` @0xb8154 / `ldrb w0,[x22,#1909]` @0xb8258, dispatch `tbz w0,#5` @0xb8150 |
| 94 | 2 | `aucReserved3` | — | 0 | — |
| 96 | 32 | `rTxBfPfmuInfo` | 3rd argument (`prTxBfPfmuStaInfo`); **NULL** except from `rlmBfStaRecPfmuUpdate` | all 0 | `cbz x22`… `ldp/stp` 32 B @0xb7f58–0xb7f64 |
| 128 | 1 | `ucTxAmsduInAmpdu` | `prWifiVar->ucAmsduInAmpduTx` (`+0xCDA`, =1); **optionally ANDed** with `ucVhtAmsduInAmpduTx` (`+0xCDE`, =1) if `phyTypeSet` bit5 (VHT), or with `ucHtAmsduInAmpduTx` (`+0xCDC`, =0) if `phyTypeSet` bit4 (HT) **and** `prStaRec->u4Flags` bit3 — for our station bit3 is 0, so no masking | **1** | @0xb8104; mask only on the branches at @0xb8124 / @0xb8268, dispatch @0xb8114–0xb8120 |
| 129 | 1 | `ucRxAmsduInAmpdu` | `+0xCDB`, same masking | **1** | @0xb810c |
| 130 | 2 | `aucReserved5` | — | 0 | — |
| 132 | 4 | `u4TxMaxAmsduInAmpduLen` | `prWifiVar->u4TxMaxAmsduInAmpduLen` (`+0xD10`) | **0x1000** (4096) | @0xb813c |

`ucRtsPolicy` (**off 68**) is *computed*, never copied:

```
b815c: ldrb w0,[x22,#1872]      ; rWifiVar+0xCF0 = ucSigTaRts (default 0)
b8160: sub w0,w0,#1; cmp #1; b.ls b82c8
b8170: mov w0,#3; strb w0,[x19,#68]        ; else -> 3 = RTS_POLICY_LEGACY
b82c8: ldrb w0,[x22,#1873]      ; rWifiVar+0xCF1 = ucDynBwRts (default 0)
       if in {1,2} -> 2 (dynamic BW) else -> 1 (static BW)
```
i.e. the vendor never sends 0 ("auto") on this path; with factory defaults it sends **3**.

### Values the builder takes from `prWifiVar` (base = `prAdapter + 0xa5a60`)

Derived by matching `wlanInitFeatureOption` @0x7340 (which reads each item from the WIFI config
with a per-item **default** and stores it at a fixed offset) against the builder's reads:
`rWifiVar = prAdapter+0xa5a60`, so builder offset 1848 ⇒ `rWifiVar+0xCD8`.

| builder off | rWifiVar | field (`adapter.h:745` order) | default | evidence |
|---|---|---|---|---|
| 1848 | 0xCD8 | `ucAmpduTx` | 1 | `ldr x1,=str"AmppduTx"` @0x7438, `mov w2,#1`, `strb [x20,#3288]` @0x7448 |
| 1849 | 0xCD9 | `ucAmpduRx` | 1 | @0x7434 |
| 1850 | 0xCDA | `ucAmsduInAmpduTx` | 1 | @0x7470 |
| 1851 | 0xCDB | `ucAmsduInAmpduRx` | 1 | @0x745c |
| 1852 | 0xCDC | `ucHtAmsduInAmpduTx` | 0 | @0x7498 |
| 1853 | 0xCDD | `ucHtAmsduInAmpduRx` | 0 | @0x7484 |
| 1854 | 0xCDE | `ucVhtAmsduInAmpduTx` | 1 | @0x74c0 |
| 1855 | 0xCDF | `ucVhtAmsduInAmpduRx` | 1 | @0x74ac |
| 1872 | 0xCF0 | `ucSigTaRts` | 0 | `ldr x1,=str"SigTaRts"` (0x8348)→`strb [x20,#3312]` @0x762c |
| 1873 | 0xCF1 | `ucDynBwRts` | 0 | `strb [x20,#3313]` @0x7640 |
| 1904 | 0xD10 | `u4TxMaxAmsduInAmpduLen` | 0x1000 | `str"TxMaxAmsduInAmpduLen"`→`str [x20,#3344]` @0x78b4 |
| 1908 | 0xD14 | `ucTxBaSize` | 0x40 | `str"TxBaSize"`→`strb [x20,#3348]` @0x7a44 |
| 1909 | 0xD15 | `ucRxHtBaSize` | 0x40 | `str"RxHtBaSize"`→`strb [x20,#3349]` @0x7a58 |
| 1910 | 0xD16 | `ucRxVhtBaSize` | 0x40 | `str"RxVhtBaSize"`→`strb [x20,#3350]` @0x7a6c |
| 2896 | 0x10F0 | config item `MtkOui` | 1 | `ldr x1,=str"MtkOui"` @0x8480→`strb [x20,#240]` @0x7918 |
| 2908 | 0x10FC | config item `Probe256QAM` | 0 | `ldr x1,=str"Probe256QAM"` @0x8490→`strb [x20,#252]` @0x7954 |

`rWifiVar+0xABC` (=`prAdapter+0xa651c`, read at 0xb8000) is `prWifiVar->eRateSetting`
(`enum ENUM_REGISTRY_FIXED_RATE`): if non-zero the builder recomputes the rate fields instead of
copying them (`nicUpdateRateParams` @0x269ec, prototype `nic.h:439`, call @0xb82a0 with
`&buf[13],&buf[14],&buf[16],&buf[21],&buf[22],&buf[40]`). It is cleared whenever we attach to an
HT BSS (`str wzr,[x0,#1308]` @0xb92f4 in `cnmPeerUpdate`), so it is 0 in our scenario.

---

## 2. Builder control flow

```
cnmStaRecAlloc        @0xb83b8  ── (state 0)  ─┐
cnmStaRecChangeState  @0xb8ba8  ── (state 1,2)─┤
rlmProcessHtAction    @0xbe940  ── op-mode chg ─┼──> cnmStaSendUpdateCmd(prAdapter, prStaRec,
rlmGetVhtOpBwByBssOpBw@0xc0000  ── op-mode chg ─┤        prTxBfPfmuStaInfo=NULL, fgNeedResp=0)
rlmProcessVhtAction   @0xc1900  ── op-mode chg ─┘        @0xb7eb4   (0x4bc bytes)
```

`cnmStaRecChangeState` writes `prStaRec->ucStaState = eNewState` (`strb w21,[x19,#41]` @0xb8c0c)
and immediately re-sends the record, so the FW sees the STA record at least three times during an
association (state 0 / 1 / 2) and again on every HT/VHT operating-mode notification.

`cnmStaSendUpdateCmd` body, in order (`x19` = the 136-byte cmd buffer):

| group | instructions | what |
|---|---|---|
| sanity | 0xb7ee4 (`cbz x21`), 0xb7ee8 (`cbz x20`), 0xb7eec (`ldrb [x20,#18]` = `fgIsInUse`) | silently returns if adapter/sta NULL or the record is not in use |
| alloc+zero | 0xb7f18 `mov w2,#0x88`; 0xb7f24 `bl cnmMemAlloc(prAdapter,1,0x88)` (callee @0xb72fc); 0xb7f30–0xb7f50 17×`stp/str xzr` | 136 B zeroed |
| BF | 0xb7f54–0xb7f64 | copies 32 B of `prTxBfPfmuStaInfo` to +96 only if non-NULL |
| identity | 0xb7f68–0xb7f90 | index, type, MAC, AID, listen interval |
| PHY/rate | 0xb7f9c–0xb8004 | bss idx, desired phy, rate sets, mcs, ht cap, hw default rate |
| WMM/QoS | 0xb8008–0xb8088 | `fgIsQoS`, `fgIsUapsdSupported`, state, AMPDU param, ASEL, RCPI, UAPSD AC/SP |
| WTBL/misc | 0xb8090–0xb809c | `ucWlanIndex`, `ucBMCWlanIndex=0xFF` |
| VHT | 0xb8048–0xb8074 | VHT cap/mcs/opmode (0 at 2.4 GHz) |
| TDLS/rate-mode | 0xb80a0–0xb80d8 | traffic type, GF/SGI/STBC mode, fixed rate, link speeds, `u4Flags` |
| rWifiVar | 0xb80e0–0xb8158 | AMPDU/AMSDU enables, BA sizes, `u4TxMaxAmsduInAmpduLen` |
| RTS policy | 0xb815c–0xb8174, 0xb82c8–0xb82ec | `ucRtsPolicy` ∈ {1,2,3} |
| send | 0xb8190–0xb81b8 | `wlanSendSetQueryCmd(adapter, 0x13, fgSetQuery=1, fgNeedResp=arg4, fgIsOid=0, done=NULL unless arg4, timeout=NULL, len=136, buf, NULL, 0)`; `cnmMemFree` @0xb81c8 |

Where the *source* fields are filled (normal client association):

* **BSS/rate/phy** — `bssCreateStaRecFromBssDesc` @0xb00d0: `u2CapInfo`←`bssDesc+92`,
  `u2OperationalRateSet`←`+98`, `u2BSSBasicRateSet`←`+100` (`strh` @0xb0120–0xb0138), then
  `bssDetermineStaRecPhyTypeSet` @0xafe1c (`ucPhyTypeSet`←`bssDesc+106`, `ucDesiredPhyTypeSet` =
  `ucPhyTypeSet & prWifiVar->ucAvailablePhyTypeSet`, HT/VHT bits gated by `ucStaHt/ucStaVht`
  @0xafedc), `u2DesiredNonHTRateSet` = op-rate-set & available-set (`strh` @0xb016c),
  `ucNonHTBasicPhyType`/`fgHasBasicPhyType` @0xb0150–0xb01dc, `ucDTIMPeriod`←`bssDesc+128`
  (@0xb0174, for AP-role peers only), then `mqmProcessScanResult` and
  `nicTxUpdateStaRecDefaultRate` @0x2dc68 (sets `u2HwDefaultFixedRateCode`: 0x4b, or
  `nicRateIndex2RateCode()` from the lowest basic rate, or 0 when `PHY_TYPE_BIT_HR_DSSS`).
* **WMM/QoS** — `mqmParseAssocRspWmmIe` @0x38b40: `fgIsQoS`←WMM present (`strb [x21,#708]`
  @0x38be0), `fgIsUapsdSupported`←U-APSD bit (`strb [x21,#710]` @0x38bf8), `afgAcmRequired[0..3]`
  @0x38c20–0x38c38; no WMM IE ⇒ `fgIsQoS = 0` (`strb w0,[x21,#708]` @0x38c5c).
  `mqmParseAssocReqWmmIe` @0x38860 does the AP-side equivalent (writes 709/710/244/245/246/1244).
* **Security** — nothing in this command. The key goes to the FW through `CMD_ID_ADD_REMOVE_KEY`
  (0x07) via `wlanoidSetAddKey`, and `qmUpdateStaRec` @0x35ac8 → `qmSetStaRecTxAllowed` @0x35960
  only gates the *software* queue (`fgIsTxKeyReady` @+940, `fgIsTxAllowed`). The STA record itself
  carries no key/cipher field.
* **HT/VHT capability block** (off 40/42/44/48/49 and 21/22/24…33) — copied straight from
  `prStaRec`; see §5, this is the one group whose non-QA writer I could not locate.

---

## 3. Diff: vendor `CMD_UPDATE_STA_RECORD` (0x13) vs `mt76_connac_mcu_sta_cmd()` (0xED/0x25)

mt76 side: `mt7615/main.c:896 mt7615_mac_sta_add` → `mt7615_mcu_add_sta` (ops `sta_update_ops`,
`mt7615/mcu.c:1274`) → `__mt7615_mcu_add_sta` → `mt76_connac_mcu_sta_cmd()`
(`mt76_connac_mcu.c:1110`), which emits `sta_req_hdr` + `sta_rec_basic` + `sta_rec_ht` +
`sta_rec_amsdu` + `sta_rec_phy` + `sta_rec_ra_info` + `sta_rec_state` + `STA_REC_WTBL` (with
`WTBL_GENERIC/RX/HT/SMPS/HDR_TRANS` nested) in one message with cmd 0xED/0x25.

| vendor field (off) | value | mt76 counterpart | verdict |
|---|---|---|---|
| `ucStaIndex` (0) | staRec index 0…26 | `sta_req_hdr.wlan_idx_lo/hi` = `wcid.idx` | **same idea** (both are the FW-side slot; vendor index space is 0…26, mt76 wcid 0…31) |
| `ucStaType` (1) | 0x41 (peer = legacy AP) | `sta_rec_basic.conn_type = CONNECTION_INFRA_AP` | same meaning |
| `aucMacAddr` (2) | AP BSSID | `sta_rec_basic.peer_addr`, `wtbl_generic.peer_addr` | same |
| `u2AssocId` (8) | AID | `sta_rec_basic.aid = vif->cfg.aid`, `wtbl_generic.partial_aid` | same |
| `u2ListenInterval` (10) | ours | **absent** (only in `sta_rec_uapsd.listen_interval`, AP-mode only) | **we don't have this field** |
| `ucBssIndex` (12) | AIS bss idx | `sta_req_hdr.bss_idx` | same |
| `ucDesiredPhyTypeSet` (13) | **0x13** HR_DSSS\|ERP\|HT | `sta_rec_phy.phy_type` = `mt76_connac_get_phy_mode_v2()` = 0x13 on 2.4 GHz | same *value*, different TLV |
| `u2DesiredNonHTRateSet` (14) | op-rate-set & available | `sta_rec_ra_info.legacy` = CCK/OFDM nibbles of `supp_rates` | **different value/encoding** |
| `u2BSSBasicRateSet` (16) | AP basic rate set | `sta_rec_phy.basic_rate = (u16)vif->bss_conf.basic_rates` | different encoding of the same thing |
| `ucIsQoS` (18) | **1** | `sta_rec_basic.qos = sta->wme`, `wtbl_generic.qos` | same |
| `ucIsUapsdSupported` (19) | 0/1 | `sta_rec_apss` is **not sent at all** for a STA-mode vif (`mt76_connac_mcu_sta_uapsd()` returns early unless `vif->type == AP`) | **we leave 0** |
| `ucStaState` (20) | **2** (=STA_STATE_3) | `sta_rec_state.state = MT76_STA_INFO_STATE_ASSOC`; `sta_rec_basic.conn_state = 2` (PORT_SECURE) | numerically similar, semantically a different TLV/field |
| `ucMcsSet` (21) | 0xff (bitmask[0]) | **absent** (only inside `sta_rec_ra_info.rx_mcs_bitmask`) | **we don't have this field** |
| `ucSupMcs32` (22) | 0/1 | **absent** | **we don't have this field** |
| `aucRxMcsBitmask` (24..33) | 10 B HT RxMCS | `sta_rec_ra_info.rx_mcs_bitmask[10]` | same data, different TLV |
| `u2RxHighestSupportedRate` (34) | 0 | **absent** | we leave 0 |
| `u4TxRateInfo` (36) | 0 | **absent** | we leave 0 |
| `u2HtCapInfo` (40) | AP's HT cap info | `sta_rec_ht.ht_cap` | same data, different TLV |
| `u2HtExtendedCap` (42) | AP's HT ext cap | **absent** | **we don't have this field** |
| `u4TxBeamformingCap` (44) | AP's TxBF cap | **absent** (TxBF is a separate `STA_REC_BFEE` used only by mt7915+) | **we don't have this field** |
| `ucAmpduParam` (48) | AP's A-MPDU params | `sta_rec_phy.ampdu` = factor\|density<<2, and `wtbl_ht.af/mm` | same data, different TLV |
| `ucAselCap` (49) | AP ASEL | **absent** | **we don't have this field** |
| `ucRCPI` (50) | peer RCPI | `sta_rec_phy.rcpi` = `info->rcpi` — `__mt7615_mcu_add_sta()` never sets it, so **0** | **we leave 0** (vendor also 0 unless measured) |
| `ucNeedResp` (51) | 0 | n/a (mt76 always expects a response: `mt76_mcu_skb_send_msg(..., true)`) | different protocol |
| `ucUapsdAc` (52) | 0 | absent (see above) | we leave 0 |
| `ucUapsdSp` (53) | 0 | absent | we leave 0 |
| `ucWlanIndex` (54) | WTBL idx | `sta_req_hdr.wlan_idx` / `wcid.idx` | same |
| `ucBMCWlanIndex` (55) | **0xFF** | **absent** (mt76 keeps the BMC index per-BSS in `bss_info_omac`/dev-info) | **we don't have this field** |
| `u4VhtCapInfo`, `u2Vht*` (56..67) | 0 | `sta_rec_vht` only when VHT | n/a here |
| `ucRtsPolicy` (68) | **3** (legacy) | `sta_rec_phy.rts_policy` is **never assigned** ⇒ 0 ("auto") | **we set a different value** |
| `ucVhtOpMode` (69) | 0 | `sta_rec_state.vht_opmode` (0 here) | same |
| `ucTrafficDataType…ucTxStbcMode` (70..73) | 0 | **absent** | we leave 0 |
| `u2HwDefaultFixedRateCode` (74) | 0 / 0x4b / 0x80 | **absent** | **we don't have this field** |
| `ucTxAmpdu` (76) | **1** | **absent** (mt76 never tells the FW "TX A-MPDU enabled for this STA"; it only adds `sta_rec_ba`/`wtbl_ba` later on ADDBA) | **we don't have this field** |
| `ucRxAmpdu` (77) | **1** | **absent** | **we don't have this field** |
| `u4FixedPhyRate` (80) | 0 | absent | we leave 0 |
| `u2Max/MinLinkSpeed` (84/86) | 0 | absent | we leave 0 |
| `u4Flags` (88) | 0 (+bit4 = 0x10 conditionally) | absent | we leave 0 |
| `ucTxBaSize` (92) | **0x40** | **absent** (BA window only via `sta_rec_ba.winsize` on ADDBA) | **we don't have this field** |
| `ucRxBaSize` (93) | **0x40** | **absent** | **we don't have this field** |
| `rTxBfPfmuInfo` (96..127) | all 0 | absent | we leave 0 |
| `ucTxAmsduInAmpdu` (128) | **1** | `sta_rec_amsdu.amsdu_en` (connac2 path, `mt76_connac_mcu_sta_amsdu_tlv`) | similar, different TLV |
| `ucRxAmsduInAmpdu` (129) | **1** | absent | **we don't have this field** |
| `u4TxMaxAmsduInAmpduLen` (132) | **0x1000** | absent (`sta_rec_amsdu.max_mpdu_size` carries the MPDU length exponent, different meaning) | **we don't have this field** |

---

## 4. The five most suspicious differences, ranked

### 4.1 We send a different command: 0xED/0x25 TLVs where the vendor uses flat 0x13

Evidence: the vendor's only normal-path STA-record sender is `cnmStaSendUpdateCmd` with
`ucCID = 0x13` and a 136-byte flat payload (§0, §2). The TLV path (`wlanoidStaRecUpdate` @0x14778,
`ucCID 0xED`, `ucExtCID 0x25`, 8-byte `CMD_STAREC_UPDATE` header, TLV body) is reachable **only**
from the `iwpriv` handler `Set_StaRecCmmUpdate` @0x6bc30 (`sscanf`-parsed 9 fields; single
`R_AARCH64_CALL26` to `StaRecCmmUpdate` @0x6bcf0), i.e. it is a QA/debug facility. The vendor's
TLV tag enum for this part stops at `STA_REC_BA = 6` (`wlan_oid.h:932`) — there is no
`STA_REC_HT/PHY/STATE/APPS` tag in its vocabulary, whereas mt76 sends tags 9/0x15/7/11/5 in the
same message.

Consequence if the mt7663 firmware's 0x25 handler is (as the vendor's usage suggests) not the same
code path as its 0x13 handler: the STA's `phy_type`, `state` and `ht_cap` may never be recorded,
and no rate/BA configuration is derived for the wcid — the classic "management frames go out, QoS
data never leaves the chip" signature (mgmt goes through the per-BSS/BMC path, which works).

The state byte is the sharpest part of this. In the vendor the *last* record the FW receives for an
associated station carries `ucStaState = 2`, and `mac.h:337–343` spells out what that means:
`STA_STATE_1`(0) = "Accept Class 1 frames", `STA_STATE_2`(1) = "Class 1 & 2", **`STA_STATE_3`(2) =
"Accept Class 1, 2 & 3 frames"** — 802.11 Class 3 *is* data. So the vendor explicitly promotes the
station to Class-3 in the STA record, at `cnmStaRecChangeState` time, in this exact command. mt76
has the same numeric value only inside `sta_rec_basic.conn_state`/`sta_rec_state.state` in the
*other* (TLV) message. If this firmware keys the Class-3 gate on the 0x13 record, mt76's station
stays at Class 1 forever: mgmt (Class 1) works, every data frame is refused. That is exactly the
observed symptom, and it makes "send the flat 0x13 record with `ucStaState = 2`" the first
experiment I would run.

### 4.2 Per-station QoS/aggregation parameters are never announced at add time

The vendor tells the firmware, in the *same* record that creates the station:
`ucIsQoS=1`, `ucTxAmpdu=1`, `ucRxAmpdu=1`, `ucTxBaSize=0x40`, `ucRxBaSize=0x40`,
`ucTxAmsduInAmpdu=1`, `ucRxAmsduInAmpdu=1`, `u4TxMaxAmsduInAmpduLen=0x1000` (offsets 18, 76, 77,
92, 93, 128, 129, 132 — §1). mt76 has **no field at all** for the four A-MPDU/A-MSDU enables and
the two BA sizes at sta-add; it only sends `sta_rec_ba` when mac80211 opens a BA session.
If the FW will not schedule a QoS-data MPDU for a wcid that is not marked "A-MPDU capable", a
QoS-only data path would stall exactly as observed while non-QoS (`sta->wme=0`, the diag hack in
`mt7615/main.c`) still works. Cheap experiment: keep `wme` and set these bytes.

### 4.3 The rate/MCS description of the peer is fragmented across TLVs we may not be landing

Vendor puts everything the FW needs to build the WTBL rate table into one place: desired PHY type,
desired non-HT rate set, BSS basic rate set, `ucMcsSet`, the 10-byte RxMCS bitmask, HT cap info,
A-MPDU params, and `u2HwDefaultFixedRateCode` (offsets 13, 14, 16, 21, 24–33, 40, 48, 74).
mt76 spreads the same information over `sta_rec_phy` (phy_type/basic_rate/ampdu), `sta_rec_ra_info`
(legacy/rx_mcs_bitmask), `sta_rec_ht` (ht_cap) and the WTBL HT TLV — and has **no**
`u2HwDefaultFixedRateCode` equivalent, which the vendor computes as a real rate code
(0 / 0x4b / 0x80) in `nicTxUpdateStaRecDefaultRate` @0x2dc68. If the FW uses that field as the
station's starting rate and it is absent, the STA can have an empty rate table at the moment the
first data frame is queued. Note mt76's `sta_rec_phy.rcpi` is also 0.

### 4.4 We announce the station once; the vendor re-announces it at every state/op-mode change

`cnmStaRecChangeState` @0xb8ba8 rewrites `ucStaState` (@0xb8c0c) and re-sends the whole record for
*each* transition (alloc → state 1 → state 2), and `rlmProcessHtAction` / `rlmProcessVhtAction` /
`rlmGetVhtOpBwByBssOpBw` re-send it on every HT/VHT operating-mode notification
(0xbe9c8, 0xbea7c, 0xc0a0c, 0xc0a68, 0xc0b74, 0xc1b30). The final record the FW holds is
"state 2 + current bandwidth". mt76 sends one record at `sta_add` and then only the
`EVENT_ID_...`-less WTBL/BA updates; nothing re-asserts `conn_state = PORT_SECURE` after a
bandwidth/op-mode change. If the FW drops or downgrades the record on channel-width switching,
mt76 never restores it.

### 4.5 WTBL ownership: vendor lets the FW build it, we write it ourselves (and never tell the FW about BA)

In the vendor there is no host-side WTBL programming for a normal station at all (see
`vendor-wtbl-bits.md` §3 — no WTBL window, no WTBL accessor, no WTBL MCU command in the normal
path); the WTBL entry, its rates and its BA configuration are derived by the FW from
`CMD_UPDATE_STA_RECORD`. mt76 instead sends `WTBL_UPDATE` content inside the same STA_REC message
(`WTBL_GENERIC` with `muar_idx = mvif->omac_idx`, `partial_aid = aid`, `qos = sta->wme`;
`WTBL_RX` with `rca1/rca2/rv = 1`; `WTBL_HT` with `ht=1, af, mm, ldpc`; `WTBL_SMPS`;
`WTBL_HDR_TRANS`). Two independent descriptions of the same station now have to agree; the vendor
never has to. `ucBMCWlanIndex = 0xFF` (off 55) has no mt76 counterpart either — if the FW needs a
per-STA BMC index and reads whatever we leave there (absent ⇒ no such field ⇒ 0), group-addressed
traffic to that station's BSS may be misattributed.

Also worth a look, but lower: `ucRtsPolicy` — vendor 3 ("Legacy"), mt76 0 ("Auto") — and the
`u4Flags` bit4 derived from the "MtkOui"/"Probe256QAM" config items (off 88).

---

## 5. What I could not determine (re-check addresses)

1. **Who fills `prStaRec->{ucMcsSet, fgSupMcs32, aucRxMcsBitmask, u2HtCapInfo, u2HtExtendedCap,
   u4TxBeamformingCap, ucAselCap, ucAmpduParam}` in the *normal* association path.** The only
   in-binary writer of that whole block is `cnmPeerUpdate` @0xb90b4 (`strh [x1,#84]` @0xb9314,
   `strb [x1,#86]` @0xb931c, `strh [x1,#88]` @0xb9324, `str [x1,#92]` @0xb932c, `strb [x1,#96]`
   @0xb9334, `strb [x1,#64]` @0xb933c, `stur x0,[x1,#66]` @0xb9354, `strh [x1,#74]` @0xb935c) —
   and `cnmPeerUpdate` is a **`priv_driver` OID handler** (`(prAdapter, pvSetBuffer, u4SetBufferLen,
   pu4SetInfoLen)`, `cnm_mem.h:1091`; only reference is a table entry at
   `.text.unlikely+0x86b58`), i.e. an injection path, not association. `bssCreateStaRecFromBssDesc`
   @0xb00d0 does *not* copy them, and `bssUpdateStaRecFromAssocReq` @0xb2380 is an **empty thunk**
   (0x18 bytes, body is `ldp; ret`). Either the fields stay 0 for a client association (then the
   vendor's own 0x13 record has an all-zero HT block, which would be surprising) or the copy
   happens in a `scanFillBssDesc`-family function I did not identify. Re-check with:
   `grep 'strh.*\[x[0-9]+, #84\]'` over the whole disassembly (only 0xb9314, 0xbbd04, 0xbbd24,
   0xbbd64, 0xbbddc), and note the last four are an unnamed local function right after
   `rateGetLowestRateIndexFromRateSet` @0xbba90, which only toggles HT-cap bit1 (40 MHz):
   `ldrh w0,[x1,#84]; orr w0,w0,#2; strh w0,[x1,#84]` @0xbbd04 (and `and ~2` @0xbbd64).
2. **`u2AssocId` (off 8) is written as 0 at 0xb91a0** in that injection path; the store that puts
   the real AID into `prStaRec+52` was not found (no `strh` to offset 52 anywhere in the module —
   the SAA code may use a computed pointer). If it stays 0, the vendor's record carries AID 0.
3. **`u4TxRateInfo` (off 36) and `u2RxHighestSupportedRate` (off 34)**: no writer found; both are
   probably 0 in every real record. Not verifiable from this build.
4. **Semantics (not identity) of `rWifiVar+0xCF0`/`+0xCF1`** (the two bytes behind `ucRtsPolicy`)
   and of `rWifiVar+0x10F0`/`+0x10FC` (`u4Flags` bit 4). Offsets *and* config-item names are
   certain (`SigTaRts`, `DynBwRts`, `MtkOui`, `Probe256QAM`: each is a
   `ldr x1,=<str>` + `wlanCfgGetUint32(prAdapter, str, default)` + `strb [base+off]` triple, see
   the §1 table), but *what the firmware does with* "SigTaRts"/"MtkOui" in the STA record is not
   derivable from this module, so the mapping "vendor sends ucRtsPolicy=3" is solid while
   "3 means the FW uses legacy RTS" rests on the header comment
   `nic_cmd_event.h:2620`. Note also that the `WIFI_VAR` layout around 0xCC0–0xD30 depends on the
   `CFG_ENABLE_WIFI_DIRECT`/`CFG_SUPPORT_802_11AC` build flags, so the *struct member* names are
   inferred from `adapter.h:745` order, not from the binary.
5. **`ucStaType` = 0x41** is derived from `wlan_def.h:1002` + the `cmp w0,#0x41` / `#0x42` tests in
   `bssDetermineStaRecPhyTypeSet` @0xafe4c/0xafe60 (0x41 = legacy AP, 0x42 = P2P GO). For a
   client-mode STA whose peer is a legacy AP this is 0x41 — high confidence but not proven by a
   store.
6. **What the FW does with `ucTxBaSize`/`ucRxBaSize` = 0x40.** Both are plainly passed through
   from the config items `TxBaSize`/`RxHtBaSize`/`RxVhtBaSize` (default 0x40), but the field is a
   *byte* while a BA window is 64…1023, so 0x40 is presumably a size *code*, not a count — labelled
   **GUESS**, not derivable from this module.
7. **Whether the FW's 0x13 and 0xED/0x25 handlers converge.** Nothing in this module proves or
   refutes it (the FW image is not in the tree). §4.1 is ranked first because of the vendor's own
   usage, not because the FW behaviour is known.
