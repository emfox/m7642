# 147 · DSP2 完整加载链反汇编：code 实际内嵌在 utpa2k.ko

## 1. 完整产物

在 `m7642-build/analysis/audio-dsp2/`：

```text
utpa2k-full.dis        完整 utpa2k 反汇编，1,484,474 行 / 64 MB
utpa2k.nm              带大小符号表
dsp2-callgraph.txt     从核心入口展开的完整调用图（约 273 个函数闭包）
dsp2-chain-full.s      链上 273 个函数的完整函数体（约 1.2 MB）
key-callers.txt        关键函数调用者清单
```

不是只截取片段；`utpa2k-full.dis` 是整模块反汇编，`dsp2-chain-full.s` 是
加载链的完整函数体闭包。

## 2. 实际加载流程（完整链）

### 入口与初始化

```text
_MApi_AUDIO_Initialize
  -> MDrv_AUDIO_Init
       -> HAL_AUDIO_GetChipType
       -> MDrv_AUDIO_InitMMIO (映射音频 MMIO)
       -> HAL_AUDIO_SetPlayFileFlag
  -> MDrv_AUDIO_WriteInitTable / WritePreInitTable
  -> MDrv_AUDIO_DecoderLoadCode
       -> HAL_AUDIO_DecoderLoadCode
  -> MDrv_MAD2_SetMemInfo
       -> HAL_MAD2_SetMemInfo
  -> MDrv_SOUND_Init / MDrv_SIF_Init
  ...
```

### DSP2 reboot/启动

```text
MDrv_AUDIO_RebootDSP / MDrv_AUDIO_DspReboot
  -> MDrv_MAD2_RebootDsp
       -> HAL_MAD2_RebootDsp
            -> HAL_SIF_GetDspCodeType
            -> HAL_AUDIO_GetDsp2CodeType
            -> HAL_MAD2_RSTMAD_DisEn_MIUREQ
            -> HAL_MAD2_SetMemInfo
            -> HAL_AUDSP_DspLoadCode(type)
            -> HAL_AUDIO_SeSystemLoadCode
            -> HAL_SIF_SendCmd(0x44,...)
            -> MsOS_DelayTask
```

`MDrv_AUDIO_DspBootOnDDR -> HAL_AUDIO_DspBootOnDDR` 只写一个内部
init-flag；调用者 `_MApi_AUDIO_SetFwStatus`。它不是实际 code loader。

### DSP2 mailbox（HAL_MAD2_SetMemInfo）

实际写 PM/DSP mailbox 的序列在 `HAL_MAD2_SetMemInfo`：

```text
HAL_AUDIO_AbsWriteReg(0x112a90, base low)
HAL_AUDIO_AbsWriteMaskByte(0x112ac0, base high nibble)
HAL_AUDIO_AbsWriteMaskReg(0x112a20, power bits)
HAL_AUDIO_AbsWriteReg(0x112d82, 0)
HAL_AUDIO_AbsWriteReg(0x112d84, 0x28)
```

对应 Android mailbox：

```text
0x2a90 = 0x2a91
0x2ac0 = 2
0x2d82 = 0
0x2d84 = 0x28
```

## 3. Code 来源：已在模块 .data 内嵌可重定位代码块

`HAL_AUDSP_DspLoadCode` 用的默认表：

```text
x23 = .data + 0x84deb0
table entry base = x23 + 0x668 = .data + 0x84e518
```

表的 `.rela.data` 重定位直接指向模块内的 DSP code：

```text
entry0: mst_codec_dec_pm1/pm2/pm3
entry1: mst_codec_pm1/pm2/pm3/pm4
entry3: mst_codec_sif_btsc_pm1/pm2/pm3
entry4: mst_codec_sif_palsum_pm1/pm2/pm3
```

代码块在模块 `.data` 中（D=数据/代码表）：

```text
mst_codec_pm1            0x4704
mst_codec_dec_pm1..4     0x18/0x27/0x09/0x18
mst_codec_pm2..4         0x2b2/0x1c59/0x09
mst_codec_sif_btsc_pm1..3
mst_codec_sif_palsum_pm1..3
```

更大的代码块：

```text
mst_codec_r2          0x294ecc
mst_codec_r2_MS12V22  0x1ddef4
```

目前尚未找到对 `mst_codec_r2`/`_MS12V22` 的直接重定位引用；它们可能是
基本 code/其它 DSP 路径，下一步确认。

## 4. 运行期覆盖接口

- `g_loadcodeinfo` 是 `.bss` 的 0x10 字节指针+标志，由
  `HAL_AUDSP_SetDspLoadCodeInfo` 写入，`HAL_AUDSP_GetDspLoadCodeInfo` 读取；
- `HAL_AUDIO_SetDspBaseAddr` / `MDrv_AUDIO_SetDspBaseAddr` 通过
  Utopia ioctl 接受外部 base；
- `MApi_AUDIO_AseSetBinAddress -> MDrv_SOUND_AseSetBinAddress ->
  HAL_SOUND_AseSetBinAddress` 后者是空 stub；
- `HAL_AUDIO_GetDspBinBaseAddr` 返回运行期 base，不是固定 firmware 文件。

## 5. 结论

DSP2 code 至少在默认路径中已内嵌在 `utpa2k.ko` 的 `.data`，不是缺少
一个外部 firmware 文件。Android 的 `DSP Load Code Ack timeout` 应被视为
加载/握手失败，原因可能是 SIF/IDMA、时钟/电源、code type/参数或调用顺序，
而不是“文件不存在”。后续应检查
`HAL_AUDSP_DspLoadCodeSegment`/`HAL_AUDIO_SeSystemLoadCode` 的 ACK 条件。
