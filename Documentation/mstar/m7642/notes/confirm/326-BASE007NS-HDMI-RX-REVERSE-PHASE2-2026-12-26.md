# 326 · HDMI 逆向第二阶段：CFD / HDMI 输入格式 / XC 输入路径

延续 note 325，继续逆向 KDrv_HDMI_RX、CFD、XC HDMI 接口与输入路径。

## 1. KDrv_HDMI_RX 第二批调用链

### FireCfd

`KDrv_HDMI_RX_FireCfd`（0x75170，0x1a8）：

- 参数 w0=port、w1=mode、w2=byte；
- 构造栈上 CFD 参数结构；
- w1==2 时调用：
  - `KDrv_XC_GetDynamicScalingStatusInCFD(0)`
  - `KApi_XC_GetDynamicScalingIndex`
  - `KHal_XC_GetAutoDownloadCaps`
  - `KHal_XC_ConfigAutoDownloadIndexInfo`
- 最终调用底层 **`KDrv_XC_CFD_Fire`**。

### UpdateCfdSetting

`KDrv_HDMI_RX_UpdateCfdSetting`（0x761c8）调用：

```text
KDrv_HDMI_RX_FireCfd
KDrv_HDMI_RX_GetSeamlessStatus
KDrv_HDMI_RX_UpdateHDMIInfo
KDrv_XC_CFDControlGetHdmi
KDrv_XC_CFD_GetColorType / GetHDRType
KDrv_XC_CFD_IsCustomerControlPointChange
KDrv_XC_CFD_SetChromaSamplingParams
KDrv_XC_CFD_SetHdmiParam
KDrv_XC_CFD_SetMainCtrl
KDrv_XC_CFD_SetTMOParam
KDrv_XC_CFD_UpdateTMOQmapGrule
KDrv_XC_CFD_Wrapper_UpdateControlPointStatus
KDrv_XC_GetHdmiHdr10PlusEmp / GetHdmiHdr10PlusVsif
```

### CheckHdrMetadata

`KDrv_HDMI_RX_CheckHdrMetadata`（0x759f8，0x758）调用：

```text
KDrv_HDMI_RX_CheckHDMIParamInfoChange
KDrv_HDMI_RX_GetColorDepth
KDrv_HDMI_RX_GetSeamlessStatus / SetSeamlessStatus
KDrv_XC_CheckHdrHashInfo
KDrv_XC_Seamless_GetSpinlock
KDrv_XC_UpdateHdrType
MHal_HDMI_RX_GetInfoFrame
MHal_HDMI_RX_GetPacketReceiveStatus
XC_FuncParamMemAlloc / Free
```

### HdrSeamlessHandler（0x76b40，0x444）

调用：

```text
KApi_SC_ResetALLIndexSWDSCommand
KDrv_HDMI_RX_CheckHdrMetadata / FireCfd / Reset
KDrv_HDMI_RX_Get/SetSeamlessStatus
KDrv_HDMI_RX_UpdateCfdSetting / UpdateHdrPath
KDrv_XC_CFD_GetHDRType / IsFinished
KDrv_XC_CFD_SetChromaSamplingParams / UpdateHDRGrule
KDrv_XC_DS_GetSpinlock / Seamless_GetSpinlock
KDrv_XC_Hdr10PlusRefModeHandler
KDrv_XC_IsSupportUltraBlackWhite / ResetUltraBlackWhite
KDrv_XC_Seamless_UpdateFlushingBufferInfo
KHal_XC_HSE_Control / HSE_IsReady / IsFRCEnable / IsPIPEnable
MHal_HDMI_RX_FlushBufferDone / GetInputPort
```

## 2. CFD 与 HDMI 输入格式

### KDrv_XC_CFD_Fire

`KDrv_XC_CFD_Fire`（0x26c30，0x1040）调用：

```text
KApi_XC_MLoad_Fire_Ext
KDrv_XC_CFD_Wrapper_PreProcess / PreSDR / HDR / PostSDR
KDrv_XC_CFD_Wrapper_ChromaSamplingControl / FilmGrain
KDrv_XC_CFD_Wrapper_GetUpdateStatus
KDrv_XC_Debug_SetCfdFireMethod
KDrv_XC_WriteRegTable
KHal_XC_FireAutoDownload / GetAutoDownloadCaps / GetAutoDownloadTriggerMode
KHal_XC_SetAutoDownloadTriggerMode / StoreAutoDownload / WriteAutodownloadFireInfo
KKHal_XC_IsWriteHDRLutWithMenuload
```

### KDrv_XC_CFD_SetMainCtrl

`KDrv_XC_CFD_SetMainCtrl`（0x16838，0x57c）调用：

```text
KDrv_HDMI_RX_GetColorDepth
KDrv_XC_CFD_Wrapper_SetMainControl
KHal_XC_DolbyHWBonded
KHal_XC_GetHDMIColorDataFormat
KHal_XC_NotifyYUV420HDMIInput
KHal_XC_SetInputDataFormat
Shm_GetOriginMDData / GetOriginVersion / IsVaildNewVersion
XC_FuncParamMemAlloc / Free
```

### KHal_XC HDMI 小函数

反汇编显示：

```text
KHal_XC_SetInputDataFormat(0x8e384,0x3c)  只返回 1
KHal_XC_GetInputDataFormat(0x8e3c8,0x40)  只返回 1
KHal_XC_NotifyYUV420HDMIInput(0x8ec58,0x38) 小 stub
KHal_XC_GetHDMIColorDataFormat(0x8eb90,0xac) 小逻辑
KHal_XC_DisableHDMI422To444(0x8cfe0,0x78c) 大量 FSS RegTransfer + MLoad
```

因此 HDMI 输入颜色格式/422 路径的真正寄存器配置在
`KDrv_XC_CFD_*`、`KDrv_XC_MLoad_*` 和 `FSS_RegTransfer` 中，
而不是这几个 KHal 访问器。

## 3. 输入源 / XC 输入路径

### MApi_XC_EX_SetInputSource

`MApi_XC_EX_SetInputSource`（0x12b528，0xb4）：

- 调用 **`UtopiaIoctl` cmd = 0x17**，参数为源/端口相关值；
- 不是直接写 XC 寄存器，走 Utopia XC ioctl。

### MApi_XC_EX_DisableInputSource

- 走 `UtopiaIoctl`（同一 XC ioctl 通道）。

### MDrv_HDMI_AssignSourceSelect

`MDrv_HDMI_AssignSourceSelect`（0x19a340，0xc0）：

- 使用 `UtopiaOpen`/`UtopiaIoctl`，ioctl cmd = 0x20；
- 与公开源码 `Drv_HDMI_AssignSourceSelect` 调用
  `KDrv_HDMIRx_GetSourceSelect` 对应；
- 属于 HDMI InfoFrame source select，不是最终显示输入 mux 本身。

### MDrv_XC_DisableInputSource

`MDrv_XC_DisableInputSource`（0x1af698，0x5e8）真正调用：

```text
MDrv_SC_CheckMuteStatusByRegister
MDrv_XC_Enable_Extra_Request
MDrv_XC_FireReginVsyncBlank
MDrv_XC_Get_Semaphore / Release_Semaphore
MDrv_XC_IsFSSEnabled
MDrv_XC_MLoad_Fire / MLoad_GetStatus / MLoad_WriteCmd
MDrv_XC_Resource_Mapping
MDrv_XC_WriteReginVsyncBlank
MHal_XC_CMAPatch / FSS_BankTransfer / SetOfflineSource
```

这是输入禁用/切换的复杂路径，包含 FSS/MLoad/同步 blank，不是单个寄存器写。

### Mux dispatch

```text
MDrv_XC_mux_dispatch(0x175b5c) -> Hal_SC_mux_dispatch
MDrv_XC_MUX_MapInputSourceToVDYMuxPORT(0x175d80)
  -> MDrv_XC_Mux_GetPort
```

## 4. 源码映射状态

`mdrv_hdmi.c` 的 78 个 HDMI/HDCP 函数已生成
`analysis/hdmi-rx/reverse/source_binary_map.tsv`：

- 简单名字匹配可确认 61 个（包括 `MDrv_HDMI_EX_*` / `MDrv_HDMI_*`）；
- 其余函数（`_drv_HDMI_PollingTask`、`Drv_HDMIRx_HW_Init`、
  `Drv_HDMI_WriteEDID/ReadEDID`、`Drv_HDMI_Current_Port_Set`、
  `Drv_HDMI_GetDataInfoByPort`、`Drv_HDMI_Dither_Set` 等）
  在 `utpa2k` 导出符号中未直接找到，可能已内联/静态化/改名
  或需要从调用点确认；
- 注意：现在没有把这些未匹配函数误判为不存在，后续需逐个
  从 `mdrv_hdmi.c` 调用点和二进制引用核对。

## 5. 尚未完成

- KDrv_HDMI_RX 其余函数、KDrv_XC_CFD 大函数、KDrv_XC_MLoad/FSS 完整逆向；
- XC 输入源/显示路由实际寄存器配置路径；
- DIP/MI_CAP/MPool/MMA 视频帧捕获路径；
- mainline 可运行 HDMI RX/XC 驱动实现。

当前 TV mainline #290，`de=1`；goal active。
