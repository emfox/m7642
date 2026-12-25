# 115 · utpa2k.ko 是 DSP2/HDMI 的真正初始化载体

检查在板 Android 的 `utpa2k.ko`（kernel module，非 `prebuilt_kernel`）：

## 1. DSP2 / MAD 符号

```text
_MApi_AUDIO_Initialize / MApi_AUDIO_Init
MDrv_AUDIO_Init / MDrv_AUDIO_InitMMIO / MDrv_AUDIO_InitOtherMMIO
MDrv_AUDIO_DspBootOnDDR -> HAL_AUDIO_DspBootOnDDR
MDrv_MAD_LoadCode / HAL_MAD_LoadCode
MDrv_MAD2_RebootDsp / MDrv_AUDIO_DspReboot / HAL_AUDIO_DspReboot
HAL_MAD_LoadCode / HAL_MAD2_ReLoadCode / HAL_MAD2_SetDspIDMA
HAL_AUDSP_DspLoadCode / HAL_AUDSP_DspLoadCodeSegment
```

反汇编 `MDrv_AUDIO_DspBootOnDDR` → `HAL_AUDIO_DspBootOnDDR` 后确认：
后者只写一个内部 init-flag 字节，不写 mailbox；真正 DSP2 启动/代码加载在
`MDrv_AUDIO_Init` / `MDrv_MAD_LoadCode` / `HAL_MAD_LoadCode` 及其
`AVD_*_DSP_CODE`、`AudioInitTbl_0/1`、`AudioPreInitTbl_Clock` 表中。

## 2. HDMI

`utpa2k.ko` 中存在：

```text
MDrv_HDMI_init / MDrv_HDMI_EX_init
Hal_HDMI_init / mdrv_HDMI_InitialSetting
HDMI_IF_Initialize / HDMIRxOpen / HDMITXRegisterToUtopia
```

而在板 4.9.118 内核镜像本身没有 `Hal_HDMI_init` / `MDrv_HDMI_init`，
mboot 中的同名代码也没有在 bootcmd 路径执行。因此 HDMI RX 的初始化是
Android 加载 `utpa2k.ko` 后完成的，不是内核镜像或 mboot 自带。

## 3. 结论

mainline 上 DSP2 mailbox 和 HDMI RX 主块全 0 的直接原因：随 Android 加载的
`utpa2k.ko`（4.9 ABI 的 Utopia kernel module）没有/无法在 7.4 内核加载。
声音和 HDMI 若要实现，工作不是补一个缺少的硬件寄存器初始化，而是从
`utpa2k.ko` 二进制的 `MDrv_MAD_LoadCode`/`HAL_MAD_LoadCode` 与
`MDrv_HDMI_init` 等函数恢复可移植的最小初始化 + DSP code/HDMI 状态机；
这是一条比 GPU job-slot 状态机更大的移植线。

当前 TV mainline #72，p8 stock；go2rtc/摄像头 fallback 可用。
