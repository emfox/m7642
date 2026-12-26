# 328 · HDMI 逆向第四批：DeInit/Reset/Seamless/HDR Path/EMP

## 1. KDrv_HDMI_RX_DeInit

`KDrv_HDMI_RX_DeInit`（0x76498，0xa0）：

- 再次清零与 `KDrv_HDMI_RX_Init` 相同的全局 HDMI RX 状态
  （`.bss+0xa818` 及端口数组/0xa80..0xcc0/0x470 区）；
- 调用 `KHal_HDMI_RX_DeInit`。

## 2. KDrv_HDMI_RX_Reset

`KDrv_HDMI_RX_Reset`（0x76a08，0x124）调用：

```text
MHal_HDMI_RX_ResetPacketReceiveStatus
KDrv_XC_SetHdmiHdr10PlusVsif
KDrv_XC_Seamless_GetSpinlock / PreHandler
_raw_spin_lock_irqsave / unlock
KDrv_XC_CFD_SetFinishStatus
KDrv_XC_CFD_SetParamsReady
```

同时清对应端口的 packet/状态字段，并清零：
`state_base + port*0x56 + 1144` 处的 byte。

## 3. SeamlessStatus

`KDrv_HDMI_RX_SetSeamlessStatus` / `GetSeamlessStatus`
（0x75338 / 0x753f8，各 0xa0）：

- 以 `global+0x470 + port*0x56` 为每端口 86 字节状态区；
- Set：从参数复制 86 字节到状态；
- Get：从状态复制 86 字节到参数；
- `KDrv_HDMI_RX_ResetSeamlessStatus`（0x754b8，0x3c）清零
  `state_base + port*0x56 + 1144` 的 byte。

## 4. KDrv_HDMI_RX_UpdateHdrPath

`KDrv_HDMI_RX_UpdateHdrPath`（0x74b78，0x100）：

```text
KDrv_XC_CFD_GetHDRType(port, ...)
  HDRType == 8  -> KHal_XC_SetHDRPath(8, ptr)
  HDRType == 16 -> KHal_XC_SetHDRPath(6 或 14, ptr)
  HDRType == 2  -> KHal_XC_SetHDRPath(6, ptr)
  其它         -> KHal_XC_SetHDRPath(8, ptr)
```

HDRType==16 时根据某些软件标志选择 6 或 14；全路径详细字段待继续。

## 5. EMP/HDR EMP wrapper

```text
KDrv_HDMI_RX_EmpHandler         -> MHal_XC_R2BYTEMSK
KDrv_HDMI_RX_HdrEmpReceived     -> KHal_HDMI_RX_HdrEmpReceived
KDrv_HDMI_RX_IncreaseNoHdrEmpCounter -> KHal_HDMI_RX_IncreaseNoHdrEmpCounter
```

`KDrv_HDMI_RX_GetEmPacket` 调 `KHal_XC_GetHdmiEmpDmaInfo`、
`MHal_HDMI_RX_GetInputPort`、`MHal_XC_R2BYTE/R2BYTEMSK`（读 EMP 数据）。

## 6. 当前状态

- 已完成 `KDrv_HDMI_RX` 多数 wrapper/查询/状态机入口的逆向；
- 尚未完成 `KDrv_HDMI_RX_HdrSeamlessHandler`、`CheckHdrMetadata` 的逐字段、
  `KDrv_XC_CFD_Fire` 大函数与 `MHal_HDMI_RX_GetInfoFrame` 的完整寄存器表；
- mainline 视频捕获仍未实现；
- 当前 TV mainline #290，`de=1`。
