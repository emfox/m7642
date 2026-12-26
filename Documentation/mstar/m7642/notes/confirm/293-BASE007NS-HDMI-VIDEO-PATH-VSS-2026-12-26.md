# 293 · HDMI RX 视频捕获路径定位：dtv_driver 的 MTGVSS/MTGVDECEX_HDMI + MI_CAP

## 1. 实际视频捕获栈

Android 运行态 `/proc/kallsyms`（`dtv_driver` 模块）显示：

```text
MTGVDECEX_HDMI_GetAudioFreq
MTGVDECEX_HDMI_GetEdidData
MTGVDECEX_HDMI_SetEdidData
MTGVDECEX_HDMI_GetInfoFrame
MTGVDECEX_HDMI_GetMode
MTGVDECEX_HDMI_GetScanInfo
MTGVDECEX_HDMI_Get4KpsSta
MTGVDECEX_HDMI_EnableHPD/DisableHPD
MTGVDECEX_HDMI_IsHdmi2Signal
MTGVDECEX_HDMI_GetColorMode
...
MTGVSS_Init
MTGVSS_ConnectAll
MTGVSS_GetFrameBuffer
MTGVSS_GetFrameBuffer_Ex
MTGVSS_CaptureOne
MTGVSS_ProcessBufDone
MTGVSS_GetAddrBase
MTGVSS_SetFrameCallback
...
```

这些符号位于 Android 的 `dtv_driver` 模块（`dtv_driver.ko`，3,201,256 B，
md5 `9d7135c07c3732ae7c2702d697a93f48`，vermagic 4.9.118+）。

`dtv_driver.ko` 导入：

```text
MI_CAP_Init/Open/CaptureOne/ProcessBufDone/...
MI_DISP_*（连接输入/显示路径）
MI_AUDIO_*/MI_AOUT_*（音频）
MI_IPU/...等其他 MI 接口
```

`dtv_driver` 和 `utpa2k`/`mik` 一样是 **4.9 ABI、闭源、依赖完整 MI/UTOPIA 栈**；
mainline 7.4 没有这些 MI/VSS 驱动。`dtv_driver` 的 `MTGVSS` 正是此前 web
资料中提到的 MStar VSS 视频捕获后端（可捕获外接 HDMI 输入），而不是
`utpa2k` 内部几条独立 HAL 函数。

## 2. 与旧 DIP capture 的区分

- 旧的 `MApi_XC_DIP_CapOneFrameFast` 试验是 **DIP/display output capture**
  路径（显示 capture 资源/trigger 返回成功但目标 buffer 未写入；
  `SC1_SCMI` HAL 为空桩）；
- HDMI RX 视频输入应走：

```text
HDMI RX PHY/MAC
  -> MTGVDECEX_HDMI_*（dtv_driver，解码/扫描/EDID/HDCP状态）
  -> MTGVSS / MI_CAP（帧缓冲捕获）
  -> MI_DISP / XC（显示/输入路由）
```

不能把 DIP OP_CAPTURE 当作 HDMI RX 视频捕获。

## 3. 外部 source 现状

在 Android 上执行：

```text
dumpsys tv_input
```

返回的 `TvInputHardwareManager` 中 `mConnections`、`mHardwareList`、
`mHdmiDeviceList` 均为空，当前没有 HDMI source / HDMI input 连接。因此
全功能 HDMI RX 的端到端“接真实 source -> HPD/EDID/DDC -> 视频帧”验证
目前受外部硬件条件限制；已有 HPD/EDID 只完成寄存器回环/内核接口验证。

## 4. 当前判断

- HPD/EDID 已在 mainline #282 树内驱动验证（见 note 292）；
- 视频捕获不是 `utpa2k` 单模块能补的；需要移植/重写
  `dtv_driver`（MTGVSS/MTGVDECEX_HDMI）以及 `MI_CAP`/`MI_DISP` 依赖；
- 没有外接 HDMI source，不能完成真实视频流验收；
- 在此之前可继续做：
  1. HPD/EDID 多端口、状态/时序寄存器读取；
  2. 反汇编 `dtv_driver` 的 `MTGVSS_*`/`MTGVDECEX_HDMI_*`，判断能否提取
     最小 VSS/MI_CAP 硬件路径；
  3. 与用户确认是否可提供外接 HDMI source（机顶盒/PC）用于端到端验收。

当前 TV 已恢复 mainline #282；HPD/EDID in-tree 驱动可用。
