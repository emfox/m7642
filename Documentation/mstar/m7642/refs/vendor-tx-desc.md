# Vendor MT7663 (MStar/MediaTek) USB TX descriptor — reverse-engineering report

Target: `ref/vendor-wifi/wlan_mt76x3_usb.ko` (identical to `vendor-drv/wlan_mt76x3_usb.ko`,
`sha1 8a8eb6bc6f1f2146a8ce6af4835674bef24259e3`, aarch64 ELF relocatable, not stripped, **no DWARF**).

Headers used (the only vendor sources available):

```
ref/vendor-wifi/pkg/unpacked/CJzchbII1g8WgeSJhSwu-master-1f5dba03f105027ce85a51b404dbd3e392260c6a/
  MT7663_AARCH/wlan_driver_f06ba7a_original/
      include/nic/nic_tx.h          <- struct HW_MAC_TX_DESC, union HW_MAC_TX_DESC_APPEND, TXD_* 
      include/nic/mt66xx_reg.h      <- struct mt66xx_chip_info (fields confirmed against code)
      include/nic/connac_reg.h      <- EXTRA_TXD_SIZE_FOR_TX_BYTE_COUNT
      include/chips/cmm_asic_connac.h, include/hif_cmm.h
      chips/common/cmm_asic_connac.c, chips/mt7663/mt7663.c   <- REAL .c files, chip layer only
```

There is **no** `nic_tx.c`, `hal_tx.c`, `hif_usb.c` in the package; everything in the
`nicTx*` / `halTxUSB*` layers below was recovered from the `.ko` with
`aarch64-buildroot-linux-gnu-objdump -dr --no-show-raw-insn`.
`nm -n` was used to find the function boundaries; all addresses below are `.text` offsets
(link-time, pre-relocation).

Constants that pin the layout (source, not inference):

| constant | value | where |
|---|---|---|
| `NIC_TX_DESC_LONG_FORMAT_LENGTH` | 32 (8 DW) | `nic_tx.h:182` |
| `HW_MAC_TX_DESC_APPEND_T_LENGTH` | 44 (CR4 variant) | `nic_tx.h:222` |
| `sizeof(union HW_MAC_TX_DESC_APPEND.CONNAC_APPEND)` | **32** (4×u16 msdu_id + 2×12B ptr/len) | `nic_tx.h:895` |
| `USB_HIF_TXD_LEN` | **4** | `cmm_asic_connac.h:71` |
| `EXTRA_TXD_SIZE_FOR_TX_BYTE_COUNT` | **32** | `connac_reg.h:208` |
| `asiCapInit()` USB branch (`cmm_asic_connac.c:170`) | `u2HifTxdSize=4`, `ucPacketFormat=TXD_PKT_FORMAT_TXD_PAYLOAD(1)`, `u4ExtraTxByteCount=32`, `fillHifTxDesc=fillUsbHifTxDesc`, `u4HifDmaShdlBaseAddr=0x5000a000` | `asicCapInit` @ `0xf7fd0` |

`asicCapInit` disassembly confirming the `struct mt66xx_chip_info` offsets
(`eco_ver@104, ucPacketFormat@105, u2TxInitCmdPort@106, u2TxFwDlPort@108,
u2HifTxdSize@110, u4ExtraTxByteCount@112, u4HifDmaShdlBaseAddr@116, fillHifTxDesc@152`):

```
  f7ff4: strh wzr,[x2,#110]      ; u2HifTxdSize = 0
  f7ff8: strh wzr,[x2,#106]      ; u2TxInitCmdPort = 0
  f7ffc: strh wzr,[x2,#108]      ; u2TxFwDlPort = 0
  f8000: str  xzr,[x2,#152]      ; fillHifTxDesc = NULL
  f8004: str  wzr,[x2,#112]      ; u4ExtraTxByteCount = 0
  ...  (case MT_DEV_INF_USB)
  f801c: strh w0(4),[x2,#110]    ; u2HifTxdSize   = USB_HIF_TXD_LEN = 4
  f8024: strh w0(4),[x2,#108]    ; u2TxFwDlPort   = USB_DATA_BULK_OUT_EP4
  f8030: str  x3,[x2,#152]       ; fillHifTxDesc  = fillUsbHifTxDesc
  f8034: strh w0(8),[x2,#106]    ; u2TxInitCmdPort= USB_DATA_BULK_OUT_EP8
  f803c: str  w1(0x5000a000),[x2,#116] ; u4HifDmaShdlBaseAddr
  f8044: str  w3(32),[x2,#112]   ; u4ExtraTxByteCount = 32
  f804c: strb w20(1),[x2,#105]   ; ucPacketFormat = TXD_PKT_FORMAT_TXD_PAYLOAD
```

---

## 1. What actually goes out on the USB bulk-OUT endpoint

One URB = a concatenation of *frames*, each frame being

```
 +0  4  USB HIF TXD              (u2TxByteCount, rest zero)      <- added by halTxUSBSendData
 +4 32  HW_MAC_TX_DESC  DW0..DW7                                 <- built by nicTxFillDesc/nicTxComposeDesc
+36 32  CONNAC TXD "append"   au2MsduId[4] + arPtrLen[2]        <- fillNicTxDescAppend / fillTxDescAppendByHostV2
+68  N  802.11 frame as it goes on air, i.e. including the 4-byte CCMP/TKIP IV when encrypted
+.. 0-3 zero padding so that (4 + 32 + 32 + N) is 4-byte aligned
```
and, once per URB, 4 zero bytes appended at the very end (`halTxUSBSendAggData` @ `0xa1788`:
`str wzr,[x3,x2]` at the current write index, then `cur += 4`).

Proof of the `[32 TXD][32 append]` prepend — `nicTxFillDataDesc` @ `0x2c410`:

```
  2c42c: ldr x1,[x19]            ; x19 = prAdapter -> [prAdapter] = prChipInfo
  2c430: ldr x0,[x20,#16]        ; prMsduInfo->prPacket (skb)
  2c434: ldr w1,[x1,#68]         ; prChipInfo->txd_append_size  (= 32)
  2c438: add w1,w1,#0x20         ; + 32 (sizeof HW_MAC_TX_DESC)
  2c43c: bl  skb_push
  2c440: mov x2,x0               ; pucBuf = new skb->data
  2c450: bl  nicTxFillDesc       ; fills TXD + append in place
```

Proof of the 4-byte HIF TXD and the copy of the whole rest — `halTxUSBSendData` @ `0xa1938`:

```
  a1988: ldr w21,[x0,#128]       ; skb->len   (already 64 + payload)
  a198c: ldr x0,[x0,#216]        ; skb->data
  a1994: ldrh w0,[x23,#110]      ; prChipInfo->u2HifTxdSize = 4
  a1998: add w0,w0,w21           ; total = 4 + skb->len
  a19f4: add w7,w0,#3
  a19f8: and w26,w7,#~3          ; total_aligned = ALIGN(4 + skb->len, 4)
  a1a1c: add w1,w0,#4            ; u32 needed = cur + 4 + total_aligned   (4-byte over-reserve)
  a1a2c: strh w21,[x29,#174]     ; local u16 u2DataLen = skb->len
  a1a34: add x1,bufbase,cur      ; local uint8_t *pDest = buf + cur
  a1a3c: ldr x2,[x23,#152]       ; prChipInfo->fillHifTxDesc
  a1a4c: blr x2                  ; fillUsbHifTxDesc(&pDest, &u2DataLen)
  a1a54: ldrh w3,[x23,#110]      ; 4
  a1a64: add w0,cur,w3           ; cur += 4
  a1a70: bl  memcpy(buf+cur, skb->data, skb->len)
  a1a84: subs w23,w26,(4+len)    ; -> memset(0) the alignment padding
```

`fillUsbHifTxDesc` @ `0xf7098` (the whole function — it is 16 instructions):

```
  f70bc: str wzr,[x0]        ; *(u32 *)pDest = 0
  f70c4: ldrh w1,[x1]        ; pInfoBufLen  (= skb->len)
  f70c8: strh w1,[x0]        ; pDest[15:0] = skb->len ; pDest[31:16] = 0
```

Source (identical) in `cmm_asic_connac.c:1126`:
```c
void fillUsbHifTxDesc(IN uint8_t **pDest, IN uint16_t *pInfoBufLen) {
        /* USB TX Descriptor (4 bytes) */
        /* BIT[15:0] - TX Bytes Count (not including USB TX Descriptor and
         *             the 4-bytes zero padding) */
        kalMemZero((void *)*pDest, sizeof(uint32_t));
        kalMemCopy((void *)*pDest, (void *)pInfoBufLen, sizeof(uint16_t));
}
```
Note it does **not** advance `*pDest`; the caller advances by `u2HifTxdSize` itself.

### 1a. The 4-byte USB HIF TXD

| bits | name | value for a data frame |
|---|---|---|
| 15:0 | `u2TxByteCount` | `skb->len` = 32 (TXD) + 32 (append) + payload |
| 31:16 | — | 0 (always) |

This is the *only* per-URB framing header. There is no length/next-valid bit per frame;
frames are implicitly back-to-back and the URB length is `urb->transfer_buffer_length`.

---

## 2. `struct HW_MAC_TX_DESC` — DW0..DW7 (bytes 0..31)

Offsets below are relative to the start of the 32-byte TXD (`prTxDesc`/`pucBuf`).
Bit numbers are per-dword, as in `nic_tx.h`. "writer" = function + address that produces the value.

### DW0 (bytes 0..3)

| byte.bit | dword bit | vendor name (`nic_tx.h`) | writer | value (QoS data, associated STA) |
|---|---|---|---|---|
| 0-1 | 15:0 | `TX_DESC_TX_BYTE_COUNT` | `fillTxDescTxByteCount` @`0xf75b0` | `u2FrameLength + 32`; **+32 more when `ucPacketType==0` (data)** → `payload + 64`. Mgmt: `payload + 32`. |
| 2.6:0 | 22:16 | `TX_DESC_ETHER_TYPE_OFFSET` | `nicTxComposeDesc` @`0x2bd68..0x2bd9c` | 802.11 frame: `(ucMacHeaderLength + 4 + ucLlcLength) >> 1 & 0x7f` (=19 for a 26-byte QoS header + 8-byte LLC). Non-802.11: **8** (`0x2bd6c`, default in `w2`). |
| 2.7 | 23 | `TX_DESC_IP_CHKSUM_OFFLOAD` | `nicTxFillDesc` @`0x2c3d4` | from `kalQueryTxChksumOffloadParam`, usually 0 |
| 3.0 | 24 | `TX_DESC_TCP_UDP_CHKSUM_OFFLOAD` | `nicTxFillDesc` @`0x2c3e4` | 0 |
| 3.6:2 | 30:26 | `TX_DESC_QUEUE_INDEX` | `nicTxComposeDesc` @`0x2bdc0..0x2bdf0` | `rTxTc[ucTC].ucDestQueueIndex + 4*prBssInfo->ucBssId (if port==LMAC)`, `&0x1f`. Table `.rodata+0x1c50` (stride **3**): tc0..3 → `port=0,queue=0,1,2,3` , tc4 → `port=1,queue=1`. So for BSS 0 / AC_BE: **q_idx = 0..3**, for BSS n: `4n + ac`. |
| 3.7 | 31 | `TX_DESC_PORT_INDEX` | same | `rTxTc[ucTC].ucDestPortIndex` → **0 = LMAC** for data (tc0..3), **1 = MCU** for mgmt/tc4 |

### DW1 (bytes 4..7)

| byte.bit | dword bit | name | writer | value |
|---|---|---|---|---|
| 4 | 7:0 | `TX_DESC_WLAN_INDEX` | `nicTxComposeDesc` @`0x2be08` | `nicTxGetWlanIdx(prAdapter, ucBssIndex, ucStaRecIndex)` |
| 5.4:0 | 12:8 | `TX_DESC_..._HEADER_LENGTH` / HDR_INFO | `0x2be2c..0x2be38` | `(ucMacHeaderLength >> 1) & 0x1f` → **13** for a 26-byte QoS header |
| 5.6:5 | 14:13 | `TX_DESC_HEADER_FORMAT_MASK` | `0x2be24` | **2** = `HEADER_FORMAT_802_11_NORMAL_MODE` (`0x40`). 0 = `NON_802_11` for 802.3 frames (`0x2bffc`). |
| 5.7 | 15 | `TX_DESC_FORMAT` (long) | `0x2bed0` | **1** |
| 6.0 | 16 | `TX_DESC_TXD_LENGTH` | `0x2be4c` (`and w3,#0x1d`) | **0** (buffer is `memset(0,32)` first at `0x2bd64`) |
| 6.1 | 17 | `TX_DESC_HEADER_PADDING_LENGTH` | same | 0 (`NIC_TX_DESC_HEADER_PADDING_LENGTH` = 0) |
| 6.2 | 18 | `TX_DESC_HEADER_PADDING_MODE` | same | 0 |
| 6.3 | 19 | `TX_DESC_TXD_EXTEND_LENGTH` | same | 0 |
| 6.4 | 20 | `TX_DESC_TXD_UTXB_AMSDU` | same | 0 (set only for HW A-MSDU templates, `nicTxSetHwAmsduDescTemplate` @`0x29e30`) |
| 6.7:5 | 23:21 | `TX_DESC_TID_MASK` | `0x2be5c` | **`prMsduInfo->ucUserPriority`** |
| 7.1:0 | 25:24 | `TX_DESC_PACKET_FORMAT_MASK` | `0x2bea8..0x2beb0` | `prMsduInfo->ucPacketFormat` = `prChipInfo->ucPacketFormat` (`0x2c374`) = **`TXD_PKT_FORMAT_TXD_PAYLOAD` = 1** for the USB build |
| 7.7:2 | 31:26 | `TX_DESC_OWN_MAC_MASK` | `0x2beb4..0x2bec0` | `(prBssInfo-><off 80> & 0x3f)` — own-MAC/`omac_idx` index, `0` for the primary BSS |

`nicTxGetWlanIdx` @ `0x2b520`:
```
  ldrb w20,[prAdapter,#75]      ; ucDefaultWlanIdx
  prStaRec = cnmGetStaRecByIndex(prAdapter, ucStaRecIndex)
  if (prStaRec) {
      w20 = prStaRec-><off 17>            ; ucWlanIdx
      if (w20 > 0x1f) { printk("(TX WARN) Unexpected WIDX[%u] BSS[%u] STA[%u], set WIDX to default value[%u]")
                        w20 = ucDefaultWlanIdx; }
  } else if (ucStaRecIndex == 0xff) { ... BMC/broadcast wlan idx from BSS ... }
```
→ the WTBL/wlan-index space is **0..31**; anything else is silently replaced by the default.

### DW2 (bytes 8..11)

| byte.bit | dword bit | name | writer | value |
|---|---|---|---|---|
| 8.3:0 | 3:0 | `TX_DESC_SUB_TYPE_MASK` | `0x2c010..0x2c040` | `frame_control[3:0]` (subtype) |
| 8.5:4 | 5:4 | `TX_DESC_TYPE_MASK` | same | `frame_control[3:2]` (type) → **8** for data (`0x08`), `0x00`+subtype for mgmt |
| 8.6/8.7 | 6/7 | `TX_DESC_NDP` / `TX_DESC_NDPA` | `0x2c018` (`&0xcf`) | 0 for normal frames |
| 9.0 | 8 | `TX_DESC_SOUNDING` | `nicTxFillDescByPktOption` @`0x2b9a0` | from `MSDU_OPT_SOUNDING` (bit 10) |
| 9.1 | 9 | `TX_DESC_FORCE_RTS_CTS` | @`0x2b9c0` | `MSDU_OPT_FORCE_RTS` (bit 11) |
| 9.2 | 10 | `TX_DESC_BROADCAST_MULTICAST` | @`0x2b9b0` (`0x80` when bit 9 of u4Option) | 0 for unicast data |
| 9.3 | 11 | `TX_DESC_BIP_PROTECTED` | @`0x2b9e0` | `MSDU_OPT_BIP` (bit 12) |
| 9.4 | 12 | `TX_DESC_DURATION_FIELD_CONTROL` | @`0x2b9f0` | `MSDU_OPT_SW_DURATION` (bit 14) |
| 9.5 | 13 | `TX_DESC_HTC_EXISTS` | @`0x2ba10` | `MSDU_OPT_SW_HTC` (bit 16) |
| 9.7:6 | 15:14 | `TX_DESC_FRAGMENT_MASK` | — | 0 (no fragmentation) |
| 10 | 23:16 | `TX_DESC_REMAINING_MAX_TX_TIME` (unit 32.768 µs) | `nicTxComposeDesc` @`0x2bf30..0x2bf60` | data: `rTxTc[tc].u4RemainingTxTime` = **0** → converted to **1**; mgmt (tc4): 2000 ms → **61** (`0x3d`) |
| 11.4:0 | 28:24 | `TX_DESC_POWER_OFFSET_MASK` | @`0x2bfac..0x2bfb8` | `prMsduInfo->cPowerOffset & 0x1f` (0) |
| 11.5 | 29 | `TX_DESC_BA_DISABLE` | from option/template | 0 |
| 11.6 | 30 | `TX_DESC_TIMING_MEASUREMENT` | — | 0 |
| 11.7 | 31 | `TX_DESC_FIXED_RATE` | @`0x2bfd4` | 1 only if `ucRateMode==MANUAL_CR` (2); **0 = rate comes from WTBL** |

Remaining-TX-time conversion (`0x2bf38`): `units = (u4RemainingLifetime_ms * 1000) >> 15`, clamped
to `[1,255]`; **if the table value is 0 ("no limit") the vendor writes 1**, i.e. ~33 µs.
See §7 — this is worth a second look on our side.

### DW3 (bytes 12..15)

| byte.bit | dword bit | name | writer | value |
|---|---|---|---|---|
| 15:12 | 15:12 (of the 16-bit field at off 12) | `TX_DESC_REMAINING_TX_COUNT_MASK` (bits 15:11 overall) | `0x2bfa0` | `prMsduInfo->ucRetryLimit << 11`; default from `rTxTc[tc].ucTxCountLimit` = **30** (`0x1e`) |
| 13.2:0 | 10:6 | `TX_DESC_TX_COUNT_MASK` | — | 0 (HW owned) |
| 12.1/12.0 | 1/0 | `TX_DESC_PROTECTED_FRAME` / `TX_DESC_NO_ACK` | `nicTxFillDescByPktOption` @`0x2b944/0x2b960` | PROTECTED=1 when `MSDU_OPT_PROTECTED_FRAME` (option bit 13) is set by `secIsProtectedFrame()`; NO_ACK from `MSDU_OPT_NO_ACK` |
| 12.2/12.3 | 2/3 | `TX_DESC_EXTEND_MORE_DATA` / `..._EOSP` | `nicTxSetPktMoreData`/`nicTxSetPktEOSP` | 0 |
| 14-15 | 31:16 | `TX_DESC_SEQUENCE_NUMBER` [11:0], `PN_IS_VALID` [14], `SN_IS_VALID` [15] | `0x2ba1c..0x2ba38` | SN taken from HW (both valid bits 0) unless `MSDU_OPT_MANUAL_SN` (bit 22) → then `SN_VALID=1`, `SN = u2SwSN & 0xfff` |

### DW4 (bytes 16..19) — `TX_DESC_PN_PART1`
Not written by the driver for normal data. Left 0 → the PN comes from the WTBL, i.e. the
vendor never puts CCMP/TKIP PN into the TXD (only WTBL+key cache decide). `nicTxComposeSecurityFrameDesc` zeroes it.

### DW5 (bytes 20..23)

| byte.bit | name | writer | value |
|---|---|---|---|
| 20 | `TX_DESC_PACKET_ID` (PID) | `nicTxComposeDesc` @`0x2bef0..0x2bf20` | PID allocated per wlan-index from `prAdapter+0xf2c0+wlanIdx` (byte `+10`, wraps at bit 7); if the MSDU has no `pfTxDoneHandler` and the HIF is USB, **PID = 0** (`0x2c05c`) |
| 21.0 | `TX_DESC_TX_STATUS_FORMAT` | — | 0 |
| 21.1 | `TX_DESC_TX_STATUS_TO_MCU` | `0x2bf28`, `0x2c064` | **1 whenever `pfTxDoneHandler != NULL`, and also for every frame when `infType == USB`** |
| 21.2 | `TX_DESC_TX_STATUS_TO_HOST` | — | **0** (unlike upstream mt76, which sets `MT_TXD5_TX_STATUS_HOST`) |
| 21.3/21.5 | `DA_SOURCE` / `POWER_MANAGEMENT_CONTROL` | `nicTxFillDescByPktOption` | 0 |
| 23:22 | `TX_DESC_PN_PART2` | — | 0 |

### DW6 (bytes 24..27) — fixed rate
0 for normal data (rate from WTBL). Only written for fixed-rate options
(`nicTxSetPktFixedRateOption*`) or `ucRateMode == 2`, which sets `TX_DESC_FIXED_RATE_MODE`
(byte 27 bit 7) at `0x2bfdc` while leaving rate 0.

### DW7 (bytes 28..31) — `u2SwTxTime` (SwTxTime[9:0], SPE_IDX[15:11]) + `u2PseFid`
Never written by `nicTxComposeDesc` → **0**. (Upstream writes `MT_TXD7_TYPE/SUB_TYPE/SPE_IDX=0x18`
here — for MT7663 the vendor's mapping of this dword is different, so this is one field where
"identical to upstream" cannot be true; harmless as far as TX goes, but worth knowing.)

---

## 3. The 32-byte CONNAC "append" (bytes 32..63)

`fillNicTxDescAppend` @ `0xf7330` — `memset(pucBuf+32, 0, prChipInfo->txd_append_size /*=32*/)`.
For the USB build this is the *only* filler that runs on the data path
(`nicTxFillDesc` @ `0x2c39c..0x2c3b8` calls `prChipInfo->tx_desc_ops->fillNicAppend(prAdapter, prMsduInfo, pucBuf+32)`),
so on USB **the whole 32-byte append is zero**.

The generic layout (from `union HW_MAC_TX_DESC_APPEND.CONNAC_APPEND`, confirmed by
`fillTxDescAppendByHostV2` @ `0xf748c`, used by the PCIe/AXI build):

| off | size | field |
|---|---|---|
| 0 | 4×2 | `au2MsduId[0..3]`, each `BIT(15)=TXD_MSDU_ID_VLD`. `fillTxDescAppendByHostV2`: `strh (msdu_id|0x8000), [buf+32 + idx*2]` |
| 8 | 12 | `arPtrLen[0]` = `{u4Ptr0 @8, u2Len0 @12, u2Len1 @14, u4Ptr1 @16}` |
| 20 | 12 | `arPtrLen[1]` = same at `@20/@24/@26/@28` |
| len encoding | | `u2LenX = (frame_len & 0xfff) | ((dma_addr>>20 & 0x7) << 12) | BIT(15 /*TXD_LEN_ML_V2, MSDU last*/)` (`0xf74d8..0xf7534`) |

On USB none of this is populated (no DMA address is available to the frame; the data is
copied into the URB), which is exactly why `fillTxDescAppendByHostV2` is unused here.
It is still **counted** in `TX_BYTE_COUNT` (+32).

---

## 4. Values for a normal QoS data frame from an associated STA (recap, one line each)

```
DW0 = (payload+64) | ((hdr+4+llc)>>1)<<16 | (port=0)<<31 | (qidx=4*bss+ac)<<26
      where hdr+4+llc = 38 for a 26-byte QoS header + 8-byte LLC  -> 0x13
DW1 = wlanIdx | ((mac_hdr_len>>1)&0x1f)<<8 | LONG_FORMAT(1)<<15 | HDR_FMT(2)<<13
              | TID<<21 | PKT_FMT(1)<<24 | omac<<26
      = 0x01CD_0000 | wlanIdx | TID<<21        (26/2=13 -> 0xCD in byte1, omac 0)
DW2 = (type<<4|subtype) = 0x08 | lifetime(1)<<16 | power<<24
DW3 = (30<<11) | PROTECT_FRAME   (+ SN_VALID/SN only for injected frames)
DW4 = 0                          (PN from WTBL)
DW5 = pid | 0x02<<8              (TX status to MCU)
DW6 = 0                          (rate from WTBL)
DW7 = 0
append(32) = all zero
HIF TXD    = u16 (32+32+payload)
```

### Management vs data — the fields that differ

| field | data | mgmt |
|---|---|---|
| `TX_BYTE_COUNT` | payload + **64** | payload + **32** |
| `PORT_INDEX` (DW0[31]) | 0 (LMAC, tc0..3) | **1 (MCU)** |
| `Q_IDX` (DW0[30:26]) | `4*bss + ac` | **1** (`rTxTc[4].ucDestQueueIndex`) |
| `TX_DESC_PACKET_FORMAT` | 1 | 1 |
| `ucTC / rate table` | tc0..3, `RemainingTxTime = 0` | tc4, `RemainingTxTime = 2000 ms` → field 61 |
| `TX_DESC_REMAINING_MAX_TX_TIME` | **1** | **61** |
| `TX_DESC_TYPE` | `8` (data) | `0x0X` (mgmt subtype) |
| TID | real TID | 0 (`ucUserPriority=0`) |
| own-MAC / header-length / header-format | same encoding | same |
| path | `nicTxEnqueueMsdu`→`qmEnqueueTxPackets`→`nicTxMsduQueue`→`kalDevWriteData` | `nicTxProcessMngPacket` (separate queue, `nicTxMsduInfoList`), still `kalDevWriteData` |
| TXD template | cached per (STA,TID) via `qmSetTxPacketDescTemplate` | `ucPacketType!=0` copies 32 B only, data copies 64 B (`0x2c274`) |

So DW0's port/queue and the lifetime byte are the two things that change class between the
frames that work and the frames that do not.

---

## 5. Pre-send gating / aborts (the important part)

Ordered by where they sit in the submit path. `RET` values are the vendor's `WLAN_STATUS_*`
(0xC0000001 = `WLAN_STATUS_FAILURE`, 0xC000009A = `WLAN_STATUS_RESOURCES`).

### G1 — `nicTxEnqueueMsdu` @ `0x2cef4`: management vs data split, `0x2cf74`
```
  2cf74: ldr w0,[x25,#24]        ; prMsduInfo->eSrc
  2cf78: ldr x24,[x25]           ; next
  2cf7c: cmp w0,#0x3             ; TX_PACKET_MGMT ?
  2cf84: b.ne 2cf5c              ; no -> data list
  2cf90: bl nicTxProcessMngPacket
  2cf94: cbz w0,2d11c            ; mgmt rejected -> free + printk
  ...
  2d11c:  printk("(TX WARN) Invalid MGMT[0x%p] BSS[%u] STA[%u],free it")
```
`nicTxProcessMngPacket` @ `0x2ce58` tests the STA_RECORD/BSS validity and the mgmt TX
resource (`nicTxIsMgmtResourceEnough` @ `0x2b630`). Data frames **never** take this path.
Note the asymmetry: mgmt failures are printed, data failures are silent.

### G2 — `nicTxEnqueueMsdu` (data branch, `0x2d3a4`): **`fgIsNetActive`**
```
  2d394: ldrb w3,[x19,#32]       ; ucBssIndex
  2d398: add  x1,x20,w3,sxtw #3
  2d39c: ldr  x21,[x1,#24]       ; prBssInfo = aprBssInfo[ucBssIndex]
  2d3a0: cbz  x21,2d3ac
  2d3a4: ldrb w0,[x21,#26]       ; prBssInfo->fgIsNetActive (BSS_INFO offset 26)
  2d3a8: cbnz w0,2d404           ; active -> continue
  2d3ac: ...                      ; NOT active:
  2d3c8: ldr  w2,[x3,#1740]++    ; bump "queued-but-dropped" counter
  2d3d4: bl   wlanProcessQueuedMsduInfo   ; release the skb
  2d3d8: mov  w19,#0xc0000001    ; return FAILURE
```
Offset 26 of `struct BSS_INFO` = `fgIsInUse(25)`+1 → **`fgIsNetActive`**
(`adapter.h:295`). A data frame whose BSS is not "net active" is dropped with no printk.

### G3 — `nicTxEnqueueMsdu` `0x2d420`: `ucStaRecIndex` special values
```
  2d404: bl  qmDetermineStaRecIndex     ; resolves prMsduInfo->ucStaRecIndex from addr
  2d420: ldrb w0,[x19,#31]
  2d424: cmp  w0,#0xfe
  2d428: b.eq 2d7ec                     ; 0xfe = "no STA record" -> deferred path
  2d42c: cmp  w0,#0xff
  2d430: b.ne 2d864                     ; normal unicast
  2d434: ldrb w2,[x19,#32]              ; 0xff = BMC: derive UC/TC from a per-BSS
  2d444: ... table[6*ucBssIndex + 5]     ;   table, store ucTC at [x19,#29]
```
`qmDetermineStaRecIndex` @ `0x35bb4` walks 0x1c STA_RECORDs, `memcmp(addr, staRec->aucAddr, 6)`,
and on failure sets `ucStaRecIndex = 0xfe` (`0x35c64`) — it does not drop by itself.

### G4 — `nicTxEnqueueMsdu` `0x2d4b8` / `0x2d4e4`: STA record must exist before composing
```
  2d4ac: bl  nicTxFillDataDesc      ; <- skb_push(64) + compose, happens BEFORE this test
  2d4b8: bl  cnmGetStaRecByIndex
  ...
  2d4e4: cmp w1,#0x1a              ; ucStaRecIndex vs MAX_STA_REC?
```
i.e. the descriptor is already built when the STA is looked up; a NULL STA record does not
abort here.

### G5 — `nicTxMsduQueue` @ `0x29ee0` `0x29f64` and data-path `0x2d61c`: **`halTxIsDataBufEnough`**
```
 (nicTxMsduQueue) 29f64: bl halTxIsDataBufEnough
                  29f68: cbz w0,29ff4          ; not enough -> requeue to FRONT, no kick
 (data path)      2d61c: bl halTxIsDataBufEnough
                  2d624: cbz w0,2d674          ; not enough -> put back at queue head,
                                               ;   mod_timer(dev+0xe000+0xdb8), return
```
`halTxIsDataBufEnough` @ `0xa326c` recomputes `required = u2HifTxdSize + skb->len = 4+len`
and compares it against the per-TC free byte count and the free URB context list. This is a
**deferral, not a drop** — but it is where a frame can sit forever if the ACK/TX-done side
never frees buffers.

### G6 — `halTxUSBSendData` `0xa1cf0` / `0xa1d54`: no free URB context / no FFA request
```
  a1cf0: bl glUsbBorrowFfaReq / (0x9e964)
  a1d08: cbnz w0,a19e4           ; got one -> proceed
  a1d1c: unlock
  a1d34: bl wlanProcessQueuedMsduInfo     ; free the skb
  a1d40: mov w0,#0x9a ; movk w0,#0xc000    ; return WLAN_STATUS_RESOURCES
  ...
  a1d54: (same, string "(HAL ERROR) run out of rTxDataFreeQ #1!!" / "#2!!")
```
`rTxDataFreeQ` exhaustion ⇒ **frame dropped silently** (only a HAL ERROR printk when the
debug module bit is on). The URBs are not reaped ⇒ everything queues up.

### G7 — `halTxUSBSendData` `0xa1a24`: URB full → flush and continue
```
  a1a1c: add w1,cur,#4
  a1a20: add w1,w1,w26          ; cur + 4 + ALIGN(4+skb->len,4)
  a1a24: cmp w1,urb_size
  a1a28: b.hi a1c80             ; -> halTxUSBSendAggData(); then reuse / next buffer
```

### G8 — `halTxUSBSendAggData` @ `0xa1730`: submission failures
```
  a17f4: bl usb_anchor_urb
  a188c: bl glUsbSubmitUrb
  a1890: cbz w0,a1860           ; ok -> return 0
  a18cc: printk("(HAL ERROR) glUsbSubmitUrb() error(0x%08X) (EP%d OUT)")
  a1818: bl halTxUSBProcessMsduDone   ; give the frames back
  a18f0: printk("(HAL ERROR) [SER] BYPASS USB send agg data")
```
Also note `a1708: printk("(HAL ERROR) u4AggRsvSize[%hhu] count FAIL (%u, %u)")` — the
per-AC aggregate reservation accounting.

### G9 — security / protection gates in `nicTxComposeDesc` @ `0x2be68`
```
  2be68: bl secIsProtectedFrame(prAdapter, prMsduInfo)   ; = secIsProtectedBss(BSS), FALSE for mgmt
  2be70: cbz w0,2be94
  2be74: cbz x25,2c08c            ; no STA record -> 
  2be78: ldrb w0,[x25,#613]       ; prStaRec-><off 613>  (key/WTBL-valid-ish flag)
  2be7c: cbz w0,2c08c
  2be80: ldr w0,[x20,#40]  ; u4Option
  2be88: orr w2,w0,#0x2000       ; MSDU_OPT_PROTECTED_FRAME
  ...
 (2c08c) if (fgIs802_1x_NonProtected) ... else if (ucStaRecIndex==0xff) set bit13 + 
         printk either "(RSN LOUD) Pairwise EAPoL not protect!" (.rodata+0xa4c8)
         or      "(RSN LOUD) Protect BMC frame!"             (.rodata+0xa500)
```
So protection is decided per **BSS privacy state**, and a protected frame with no/!valid STA
record still goes out (it is not dropped) — with a printk, and with `PROTECT_FRAME` possibly
not set. `[prStaRec+613]` is the per-station "security established" byte; its exact name is
not resolvable from the available headers (no `STA_RECORD_T` definition in the package) —
**ambiguous, re-check at 0x2be78**.

### G10 — TXD template
`nicTxFillDesc` @ `0x2c258` → `nicTxIsTXDTemplateAllowed` / `prStaRec->aprTxDescTemplate[ucUserPriority]`;
when a template exists the 64 (data) or 32 (mgmt) bytes are `memcpy`'d and only
`nicTxFillDescByPktOption` + `fillTxByteCount` patch it. Templates are generated by
`qmSetTxPacketDescTemplate` @ `0x358b8` ("(QM INFO) Generate TXD template for STA[%u] QoS[%u]")
and updated by `nicTxSetHwAmsduDescTemplate`. Failure to obtain one is only traced:
"(QM TRACE) Cannot get TXD template for STA[%u] QoS[%u] MSDU UP[%u]".
**Consequence: for a data frame the WTBL-derived content (wcid, own-mac, queue) is frozen
into the template at association time; a later WTBL change is not reflected unless the
template is invalidated.**

### G11 — checks that are *not* present
For completeness, the data path does **not** test: BA session state, packet number/PN,
per-STA queue length (`qmDetermineStaTxQueue` only picks a queue), `fgIsPortSecured`-style
"key installed" flag, or a per-STA TX-allowed flag at TX time
(`qmSetStaRecTxAllowed` @ `0x35960` only feeds the queue decision). So the vendor's gating
is much weaker than one would expect — it drops on BSS-not-active, mgmt-invalid, resource
exhaustion, and nothing else.

---

## 6. What the vendor does once per association / per key install

Identified call chain (addresses are the `.ko` symbols):

| stage | function | what it touches |
|---|---|---|
| STA record state machine | `cnmStaRecChangeState` @ `0xb8ba8` | drives `qmActivateStaRec` @ `0x38298` / `qmDeactivateStaRec` @ `0x381b0` / `qmUpdateStaRec` @ `0x35ac8` |
| WTBL programming | `StaRecCmmUpdate` @ `0x817a8`, `Set_StaRecCmmUpdate` @ `0x6bc30`, `wlanoidStaRecUpdate` @ `0x14778` | builds an **MCU command** (`nicTxCmd`) carrying the WTBL entry; the WTBL is *not* written by host register writes on this part |
| key install | `secSetCipherSuite` @ `0xb9dd4`, `aisBssSecurityChanged` @ `0xa8f20`, `secEnabledInAis` @ `0xba378`, `secPrivacyDumpWTBL` @ `0xbab5c` | chooses the WTBL index for the key |
| WLAN-index allocation | `secCheckWTBLAssign` @ `0xbac58`, `secHandleNoWtbl` @ `0xbb768`, `secIsUsedByStaRecEntry` @ `0xba5c8` | 32-entry WTBL, printk `"(RSN WARN) Always install gtk in same wtbl"`, `"(RSN INFO) BIP BC wtbl index:%d"`, `"(SW4 INFO) Idx %u Wtbl %u Used %u State %u ..."` |
| rate table | `mt7663_usb_sdio_set_rates`-equivalent is *inside* the MCU cmd; on the host side `nicTxUpdateStaRecDefaultRate` @ `0x2dc68` / `nicTxUpdateBssDefaultRate` @ `0x2dbc4` only update the SW copy | |
| USB/DMA init (once, at probe/cap init) | `asicCapInit` @ `0xf7fd0` → `asicUsbDmaShdlInit` @ `0xf79e8`, `asicUsbDmaShdlGroupInit` @ `0xf7658`, `asicUdmaTxTimeoutEnable` @ `0xf7dd0`, `asicPdmaHifReset(1)` @ `0xf7f30` | DMASHDL base `0x5000a000`, group min/max quota `0x3 / 0x1ff`, `PDMA_HIF_RESET` logic-reset pulse |

Register-level values that *are* decodable:

* `asicCapInit`, PCIe branch only: `HAL_MCR_WR(prAdapter, CONN_HIF_ON_IRQ_ENA, BIT(0))` — not
  executed in the USB build.
* `asicPdmaHifReset(bRelease=1)`: `PDMA_HIF_RESET |= DPMA_HIF_LOGIC_RESET_MASK`, then the
  release path clears it.
* `asicUdmaRxFlush(0)`: `u4UdmaWlCfg_0_Addr &= ~UDMA_WLCFG_0_RX_FLUSH_MASK`.
* `asicUsbDmaShdlInit` writes the group table at `USB_HIF_DMASHDL_BASE (0x5000a000)` with
  `USB_DMA_SHDL_GROUP_DEF_SEQUENCE_ORDER 0xFFFEFFFF`, min quota 3, max quota 0x1ff.
  Anything that changes these quotas changes how the FW scheduler drains the TX path —
  verified source: `cmm_asic_connac.c:128-135`, `asicUsbDmaShdlInit` body is in the `.ko`.

I could **not** find a host-side "port secured"/`LinkUp` gate that would explain a silent
drop; the association-time work that matters is the MCU WTBL update and the DMASHDL setup.

---

## 7. Things in the vendor code that look surprising (candidates for our bug)

1. `TX_DESC_REMAINING_MAX_TX_TIME = 1` for every AC data frame (`0x2bf30..0x2bf60`, table
   `rTxTc[tc].u4RemainingTxTime = 0` = "no limit" → clamped to 1, i.e. ~33 µs). Management
   frames get 61 (~2 ms). If the HW interprets the lifetime literally, every data frame is
   expired by the TX scheduler. This is *the* field that differs between working mgmt and
   non-working data on the vendor side, and upstream mt76 v6.12 does not write it at all
   (0). Verify: is `1` "minimum" or "33 µs"? Instruction addresses `0x2bf38`-`0x2bf60`.
2. `TX_DESC_TX_STATUS_TO_MCU` (DW5 bit 9) is set for data frames and
   `TX_STATUS_TO_HOST` (bit 10) is clear; upstream sets the opposite. Only affects TX-status
   reporting, but on USB the vendor also sets it for frames with no done handler (`0x2c04c`
   when `infType == USB`).
3. Data `TX_BYTE_COUNT` = payload + 64 (32 TXD + 32 append + payload); mgmt = payload + 32.
   Security/EAPOL (`nicTxComposeSecurityFrameDesc` @ `0x2bab4`) = payload + 32.
   Upstream always uses `skb->len + MT_USB_TXD_SIZE` (= +64) — matches data, off by +32 for mgmt.
4. The 32-byte append is **all zero on USB**; only PCIe fills msdu-id/ptr/len.
5. `TX_DESC` is cached per (STA,TID) as a *template* — a WTBL/wcid change after the first
   frame of a TID is not picked up until the template is regenerated.
6. `DW7` is unused (0) whereas upstream writes type/subtype/`SPE_IDX=0x18`.
7. 4-byte zero tail per URB (`0xa1788`) + per-frame 4-byte-alignment padding.

### Ambiguity / follow-up list (with addresses)
* `nicTxComposeSecurityFrameDesc` @ `0x2bab4` does not use the same field encoding as
  `nicTxComposeDesc`: it programs `HDR_FORMAT = 0 (NON_802_11)`, `ETHER_TYPE_OFFSET = 8`
  (`0x2bb50`), `PKT_FMT = 2` (`0x2bbdc`), and sets `FIXED_RATE` (`0x2bbbc`). Its second
  argument is *not* a plain `MSDU_INFO`: it reads `u2FrameLength` at `+20` and dereferences
  a pointer at `+32` to get the MSDU (see `0x2bae0`, `0x2bb4c`) — consistent with a
  `CMD_INFO`-based EAPOL TX. Only caller: `0x46f8` inside `wlanProcessSecurityFrame` @ `0x4578`.
  **Do not assume the EAPOL TXD equals the data TXD.**
* `prStaRec-><613>` (`0x2be78`) and the exact `BSS_INFO` offsets `+80` (own MAC, `0x2beb4`)
  and `+340` (`0x2bdd4`) could not be named because `STA_RECORD_T` is not in the package and
  `BSS_INFO` field offsets depend on `CFG_ENABLE_WIFI_DIRECT` / `CFG_SUPPORT_DFS_MASTER`
  build flags. `fgIsNetActive@26` *is* consistent (`adapter.h:295`) and is the only BSS flag
  the data path reads.

---

## 8. How to verify each claim on our side

Static (checkable in `kernel/linux-git/drivers/net/wireless/mediatek/mt76/`):

| claim | how to check |
|---|---|
| 32 B TXWI + 32 B append before the payload | `mt7615/usb_sdio.c:mt7663_usb_sdio_write_txwi()` — `skb_push(skb, MT_USB_TXD_SIZE)` with `MT_USB_TXD_SIZE = 64` (`mt76_connac.h:36`) and `memset(txwi, 0, 64)`. ✔ already matches |
| 4-byte USB HIF TXD before the TXWI | `mt7615/usb_sdio.c` `mt7663_usb_sdio_tx_prepare_skb()`: `put_unaligned_le32(len, skb_push(skb, 4))`; `hw->extra_tx_headroom += MT_USB_HDR_SIZE` (`usb_sdio.c:354`), `headroom += MT_USB_HDR_SIZE` in `mt7663_usb_sdio_tx_complete_skb`. ✔ matches vendor (`fillUsbHifTxDesc`) |
| 4-byte zero tail + 4-byte alignment pad | `pad = round_up(skb->len,4) + 4 - skb->len` in `usb_sdio.c`. ✔ matches vendor's `memset` pad + `halTxUSBSendAggData` tail (per-packet vs per-URB only) |
| `TX_BYTE_COUNT = payload + 64` for data | `mt7615/mac.c:mt7615_mac_write_txwi()`: `FIELD_PREP(MT_TXD0_TX_BYTES, skb->len + sz_txd)` with `sz_txd = MT_USB_TXD_SIZE`. ✔ matches data, ✘ mgmt (+32 too much) — harmless for mgmt since it works |
| `Q_IDX = wmm_idx*4 + ac`, `P_IDX = LMAC` | same function, `q_idx = wmm_idx * MT7615_MAX_WMM_SETS + mt7615_lmac_mapping(...)`, `MT_TXD0_P_IDX = MT_TX_PORT_IDX_LMAC`. ✔ matches |
| `PKT_FMT = 1` on USB | `p_fmt = is_mmio ? MT_TX_TYPE_CT : MT_TX_TYPE_SF`; `MT_TX_TYPE_CT=0, SF=1` (`mt7615/mac.h:124`). ✔ matches vendor `TXD_PKT_FORMAT_TXD_PAYLOAD=1` |
| `HDR_INFO = hdrlen/2`, `HDR_FORMAT=802_11`, `LONG_FORMAT=1` | same function. ✔ |
| `TID` in `MT_TXD1_TID` | same function. ✔ |
| `OWN_MAC` = per-vif `omac_idx` | `mvif->omac_idx`. ✔ (vendor uses `BSS_INFO+80`) |
| PN never in the TXD (DW4/DW5 = 0) | `mt7615_mac_write_txwi` does not write txwi[4]/PN. ✔ — but *check `mt7615_mac_tx_rate_val` / WTBL PN handling in `mt7615_mac_sta_add`*, and whether the WTBL entry for our wcid was ever written with a key |
| `TX_STATUS_TO_MCU` vs `_TO_HOST` | `MT_TXD5_TX_STATUS_HOST` in `mac.c`. ✘ **differs** — we set HOST (bit 10), vendor sets MCU (bit 9) |
| `REM_TX_COUNT = 30` for data | `tx_count = msta->rate_count` / `rate->count`, `MT_TXD3_REM_TX_COUNT`. ✘ **differs** (we inherit mac80211's rate count, typically 1..8) |
| `REMAINING_MAX_TX_TIME` | **we never write it (0); vendor writes 1 for data / 61 for mgmt.** Not expressible in `mt7615_mac.h` today — there is no `MT_TXD2_*` macro for it. ✘ **differs** |
| TXD template cache per (STA,TID) | we have no equivalent; we rebuild the TXWI per packet. Not a bug, but it means a WTBL-index change is immediately visible for us (good) |
| data-path gating list (§5) | we have no `fgIsNetActive`/resource gate at TX; mac80211 handles that. So the vendor's gates cannot explain our symptom *directly* — but they explain why the vendor's own frames are only sent when the BSS/STA/WTBL is fully set up |

Cannot be checked statically (needs the device):

* The value/meaning of `REMAINING_MAX_TX_TIME = 1` on real HW, and whether the DMASHDL
  quotas (`0x5000a000`, min 3 / max 0x1ff) that the vendor programs at cap-init are needed
  before the FW will schedule data frames.
* Whether the WTBL entry for our `wcid` actually contains the key + rate table (vendor:
  MCU command, dumps available via `secPrivacyDumpWTBL` / "Dump WTBL info of WLAN_IDX").
* The `[prStaRec+613]` "security established" flag's HW counterpart.
* End-to-end equivalence of the vendor's 4-byte HIF TXD *content* (`skb->len` only, upper 16
  bits zero) — compare against a USB capture of a working mgmt frame.

### Short version for our driver

Three concrete deltas that are cheap to test, in the order I would try them:

1. Write `TX_DESC_REMAINING_MAX_TX_TIME` (DW2 bits 23:16) = `1` for data frames (vendor
   behaviour, `0x2bf58..0x2bf60`) and see whether the AP starts ACKing.
2. Switch `MT_TXD5_TX_STATUS_HOST` → `MT_TXD5_TX_STATUS_MCU` (vendor, `0x2bf28`).
3. Set `MT_TXD3_REM_TX_COUNT` to 30 instead of the mac80211 rate count (vendor table
   `.rodata+0x1e78`).
