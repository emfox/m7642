# 116 · utpa2k.ko 中 DSP2/MAD 音频初始化路径

继续反汇编在板 `utpa2k.ko`：

## 1. 音频 MMIO/初始化

```text
MDrv_AUDIO_Init
  -> HAL_AUDIO_GetChipType
  -> MDrv_AUDIO_InitMMIO
  -> HAL_AUDIO_SetPlayFileFlag
MDrv_AUDIO_InitMMIO
  -> MDrv_MMIO_GetBASE (region 0x102)
  -> HAL_AUDIO_Set_MMIO_BASE
  -> HAL_AUDIO_Init_Other_MMIO_BASE
MDrv_AUDIO_WriteInitTable / WritePreInitTable
  -> HAL_AUDIO_WriteInitTable / WritePreInitTable
```

`MDrv_AUDIO_InitMMIO` 只是映射/设置音频 MMIO 基址；`WriteInitTable`
写入 `AudioInitTbl_*` / `AudioPreInitTbl_Clock` 等表。`DspBootOnDDR`
系列只设置内部 init flag，真正的 DSP 启动/代码加载仍在
`MDrv_MAD_LoadCode`、`HAL_MAD_LoadCode`、`MDrv_MAD2_RebootDsp` 及
`AVD_*_DSP_CODE` 表中。

## 2. 结论

- Android 音频初始化是 `utpa2k.ko` + 用户态 MiTV audio 共同完成的闭源链；
- mainline 7.4 无法直接加载 4.9 的 `utpa2k.ko`（且还依赖 MStar 私有
  MMIO/RIU/utopia 框架）；
- 若要实现声音，最小路线不是写一个 ALSA 卡，而是从 `utpa2k.ko` 恢复
  DSP2 的 MMIO base、mailbox、DSP code/表及 power/clock 顺序，工作量很大；
- 目前没有足够证据把它缩小为可在单轮完成的 driver。

当前 TV mainline #72；p8 stock；go2rtc/摄像头 fallback 可用。GPU 仍未启动，
声音/HDMI 仍受 utpa2k 闭源模块阻塞。
