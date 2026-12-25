# 136 · utpa2k 未内嵌音频 DSP2 code；DSP2 firmware 源仍缺失

符号审计：

```text
AVD_MSTAR_DSP_CODE     0x3400
AVD_LGE_ATSC_DSP_CODE  0x3400
AVD_LGE_MSTAR_DSP_CODE 0x3400
AVD_SEC_ATSC_DSP_CODE  0x3400
AVD_SEC_DSP_CODE       0x3400
```

这些是视频解码 DSP code，不是 DSP2 音频 code。`AudioInitTbl_*` /
`AudioPreInitTbl_Clock` 是寄存器初始化表（约 2.9 KB / 0.4 KB / 1.4 KB），
也不是 DSP2 firmware。

`HAL_AUDSP_DspLoadCode` 从 `g_loadcodeinfo` 表项读取 segment 地址/长度/
数据指针，但该表需要由用户态/`MApi_AUDIO_AseSetBinAddress` 提供；
Android `/system`、`/vendor` 未找到 `.bin` firmware，Android 自身也有
`DSP Load Code Ack timeout`。

因此声音线的当前硬阻塞是：

1. DSP2 firmware 源（不在 in-tree GPL 源码、不在已知 Android 文件、不在
   utpa2k 内嵌数据）；
2. 即使找到 firmware，还需移植 `HAL_MAD2_RebootDsp` / `HAL_AUDSP_DspLoadCode`
   的 mailbox/SIF/IDMA 序列到 mainline。

当前 TV Android、p8 stock、FCIE 可加载、go2rtc/摄像头可用。
