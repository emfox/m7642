# 86 · base007-ns 音频：厂方 DSP2/音频初始化调用链（静态）

电视再次离线期间的静态推进。厂方 `utpa2k.ko` 中确认存在完整的音频/DSP
初始化导出符号（不是 mainline 当前只有的简单 ALSA 占位）：

```text
MApi_AUDIO_Initialize
  -> MDrv_AUDIO_InitMMIO
     -> MDrv_MMIO_GetBASE(audio, ...)
     -> HAL_AUDIO_Set_MMIO_BASE
     -> HAL_AUDIO_Init_Other_MMIO_BASE
  -> MDrv_AUDIO_PCM_Init
  -> UtopiaIoctl(..., 0, 0)
```

其它关键符号：

```text
MApi_AUDIO_Init / _MApi_AUDIO_Init
MApi_AUDIO_SetDspBaseAddr / MApi_AUDIO_GetDspMadBaseAddr
  (通过 UtopiaIoctl cmd=2/3 设置/读取 DSP MAD base)
MDrv_AUDIO_DspBootOnDDR -> HAL_AUDIO_DspBootOnDDR
MDrv_AUDIO_WriteInitTable -> HAL_AUDIO_WriteInitTable
MDrv_AUDIO_WritePreInitTable -> HAL_AUDIO_WritePreInitTable
MDrv_AUDIO_RebootDSP / MDrv_AUDIO_FwTriggerDSP
MDrv_AUDIO_DmaReader_Init / DmaWriter_Init / PCMCapture_Init
```

这说明 DSP2 音频初始化并不只是 ALSA PCM 寄存器：需要先按厂方路径完成
`MDrv_AUDIO_InitMMIO`（MMIO base 来自 `MDrv_MMIO_GetBASE`）和
`DspBootOnDDR`/`RebootDSP`/`WriteInitTable` 等步骤。mainline 目前缺少这
整套 hal 初始化，之前只按 `MDrv_ALSA` 简单初始化的方向不足以启动 DSP2。

下一步（电视恢复后）优先抓 Android 端 `MApi_AUDIO_Initialize` 前后的
MMIO base、DSP base 地址，以及 `DSP2 mailbox` 写入序列，用于在 mainline
实现最小音频初始化；该方向独立于当前 GPU `/dev/dri` job ACTIVE 问题。

## 补充（静态反汇编确认）

- `MApi_AUDIO_Initialize` 实际只做：
  `MDrv_AUDIO_InitMMIO` + `MDrv_AUDIO_PCM_Init` + `UtopiaIoctl(0)`；
  并不直接逐寄存器启动 DSP2。
- `MDrv_AUDIO_InitMMIO` 调用 `MDrv_MMIO_GetBASE(..., 0x102)`，由
  `HAL_AUDIO_Set_MMIO_BASE` / `HAL_AUDIO_Init_Other_MMIO_BASE` 保存 base。
- `MDrv_AUDIO_DspBootOnDDR` 只是调用 `HAL_AUDIO_DspBootOnDDR` 设置全局
  flag，真正的 DSP 启动在后续 HAL/ALSA open 路径。
- 因此 mainline 不能只照抄 `MApi_AUDIO_Initialize` 三个调用；需要继续追
  `HAL_AUDIO_PCM_Init` / DSP boot 的实际寄存器序列以及
  `MDrv_MMIO_Init` 的 `0x102` 基址来源。
