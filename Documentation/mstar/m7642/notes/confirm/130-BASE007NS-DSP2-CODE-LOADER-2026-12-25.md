# 130 · DSP2 code loader/segments 与 firmware 来源调查

## 1. HAL_AUDSP_DspLoadCode

反汇编 `HAL_AUDSP_DspLoadCode`（utpa2k）：

- 按 code type 在表项 `x23 + 0x668 + index*0x50` 中查找；
- 每项包含 segment 的 `u32 addr`、`u32 len`、`u64 data pointer`；
- 依次调用 `HAL_AUDSP_DspLoadCodeSegment` / `HAL_AUDSP_DspVerifySegmentCode`；
- 代码加载前还会写 `0x112a7e`、`0x112a20` 等控制位。

`HAL_MAD2_RebootDsp` 调用：

```text
HAL_MAD2_SetMemInfo
HAL_AUDSP_DspLoadCode(0x4d)
HAL_AUDIO_SeSystemLoadCode
HAL_SIF_SendCmd(0x44,0,0)
delay(2)
...
HAL_SIF_SendCmd(0x44,1,0)
delay(500)
```

## 2. firmware 来源

在 Android `/system`/`/vendor` 搜索：

```text
mbf.bin, feature.bin, *mad*.bin, *dsp*.bin
```

没有找到。`/vendor/firmware` 只有 WiFi/BT 固件；`utpa2k.ko` 字符串里没有
音频 DSP 的 `.bin` 文件名。`libbddspdev.so` 是 Broadcom DSP 的
`dsp_load_bin*` 系列函数，`dsp_dev_main` 引用 `mbf.bin`/`feature.bin`，但
文件未在系统里找到，不能确认与 MStar MAD DSP2 同一条链路。音频 HAL
`mstar.hardware.audio@2.0-service` 很小，没有 DSP firmware strings。

因此 `HAL_MAD2_RebootDsp` 的 code 表可能来自 `utpa2k` 内部加载的共享
buffer/厂方用户态 `MApi_AUDIO_AseSetBinAddress` 提供的地址，当前尚未
定位到具体 firmware 文件/内存区域。下一步需要用 `probeRW` dump Android
DSP2 基址 `0x22a91000`/大小 0x280000 并对 code 表/调用者做核对。

TV 当前 Android；p8 stock；FCIE 模块可加载；go2rtc/摄像头可用。
