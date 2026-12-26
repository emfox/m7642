# 327 · HDMI 逆向第三批：XC 初始化/连接/离线源/输入禁用

## 1. KDrv_XC_HwInit

`KDrv_XC_HwInit`（0xd018，0x28）：

```text
KDrv_HDMI_RX_Init
KHal_XC_Init
KHal_XC_InitHDR
return 1
```

`KHal_XC_Init`（0x89088，0x118）写入一组 XC 寄存器：

```text
MHal_XC_W2BYTE(0xf880..0xfe80 每个 +0x100)
MHal_XC_W2BYTEMSK(0x1f3a, ...)
MHal_XC_W2BYTEMSK(0x206a, ...)
MHal_XC_W2BYTEMSK(0xfae, ...)
MHal_XC_W2BYTE(0xf84, 0xf86, 0xf88, 0xf8a)
```

按 `actual = 0x1f000000 + 2*addr` 换算，首组为
`0x1f01f100..0x1f01fd00` 步长 0x200。具体写入值需继续提取；
说明 XC 初始化和 HDMI RX 初始化是两个不同层次。

## 2. XC 输入源查询/连接

### KDrv_XC_CFD_GetInputSource

```text
端口 > 1 -> 返回 13
否则 -> global + port*8 + 599 的字节
```

这是软件状态表，不是直接硬件 mux 寄存器。

### MDrv_XC_ConnectDisplay -> MHal_XC_ConnectDisplay

`MDrv_XC_ConnectDisplay` 只是转发到 `MHal_XC_ConnectDisplay`。
后者检查：

```text
w2 == 1 直接返回
源字段 [x+9] == 0x1c 或 0x22 时：
  Hal_SC_ip_software_reset(..., -124)
  MHal_XC_SetBandwidth_Enable(..., 0/1, 0)
```

因此它不是简单的 HDMI→VOP 输入选择，而是显示连接/带宽/软件复位控制。

## 3. 离线源与资源私有区

`MHal_XC_SetOfflineSource`：

```text
UtopiaInstanceGetPrivate
MDrv_XC_Resource_Mapping
UtopiaResourceGetPrivate
```

然后按 `type=0/1/2` 写资源私有结构偏移：

```text
+0x46e4 / +0x46e8 / +0x46ec
```

（结构基址 +0x4000 后 #1764/#1768/#1772）；
是 Utopia resource/private 状态，不是简单 XC 寄存器。

## 4. 输入禁用与 FSS/MLoad

`MDrv_XC_DisableInputSource`（0x1af698，0x5e8）调用：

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

`MHal_XC_FSS_BankTransfer` 内部再调用：

```text
MHal_XC_GetOfflineSource
MHal_XC_IsFSSEnabled
MHal_XC_GetFssSource
MDrv_XC_Mux_GetPort
```

这说明真正输入禁用/切换涉及 FSS bank transfer、MLoad 命令和
vsync blank，单靠写一个 mux 寄存器无法完成。

## 5. 已确认的调用边界

- `KDrv_XC_CFD_GetInputSource`：软件状态；
- `MDrv_XC_ConnectDisplay`：显示连接/带宽；
- `MDrv_XC_DisableInputSource`：输入禁用 FSS/MLoad；
- `MApi_XC_EX_SetInputSource`：UtopiaIoctl cmd=0x17；
- `MApi_XC_EX_DisableInputSource`：UtopiaIoctl；
- `MDrv_HDMI_AssignSourceSelect`：UtopiaIoctl cmd=0x20，HDMI InfoFrame
  source select，不是最终显示输入 mux。

## 6. 下一步

继续逆向：

1. `MDrv_XC_DisableInputSource` 主路径的寄存器和 MLoad/FSS 顺序；
2. `MDrv_XC_SetInputSourceType` 的实际调用者/ioctl 分发；
3. `KDrv_HDMI_RX` 剩余函数；
4. DIP/MI_CAP/MPool 捕获链。

当前 TV mainline #290，`de=1`；HDMI 函数尚未全部逆向，mainline
视频捕获仍未实现。
