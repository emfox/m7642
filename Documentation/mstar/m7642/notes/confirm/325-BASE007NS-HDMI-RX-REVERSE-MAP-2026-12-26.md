# 325 · HDMI 相关函数完整逆向第一阶段（KDrv_HDMI_RX / MHal_HDMI_RX / 源文件映射）

本轮按路线 3 启动完整 HDMI 逆向，建立函数清单、寄存器换算规则和首批
KDrv_HDMI_RX 语义。**尚未完成全部函数**，但已从二进制中确认关键结构。

## 1. 源文件与本模块对应

### 1.1 公开源码（TCL MT9653）

本地：

```text
m7642-build/analysis/tcl-mt9653/mdrv_hdmi.c       # 94 KB，MStar copyright
m7642-build/analysis/tcl-mt9653/drv_HDMI.h
m7642-build/analysis/tcl-mt9653/drvXC_HDMI_Internal.h
m7642-build/analysis/tcl-mt9653/merak-mdrv_hdmi.c # 106 KB，新平台版本
```

`mdrv_hdmi.c` 内含 78 个 HDMI/HDCP 函数，包括：

```text
Drv_HDMIRx_HW_Init / Drv_HDMI_init / Drv_HDMI_pullhpd
Drv_HDMI_PROG_DDCRAM / READ_DDCRAM / WriteEDID / ReadEDID
Drv_HDMI_*/MDrv_HDMI_IOCTL / HDCP14/HDCP22/SCDC
```

与 `utpa2k.ko` 的符号族对应关系（名称风格）：

```text
utpa2k: MDrv_HDMI_EX_*   (API wrapper)
        MDrv_HDMI_*      (HDMI/HDCP core)
        _mdrv_HDMI_*     (packet parser / task / check)
源文件:  Drv_HDMI_* / _drv_HDMI_* / MDrv_HDMI_*
```

`utpa2k` 的 HDMI/HDCP/DIP 清单共 860 条（当前正则含 DIP），保存在
`analysis/hdmi-rx/reverse/symbols-utpa2k-hdmi.txt`。

缺失的公开头文件：`drvXC_HDMI_if.h`、`mdrv_hdmirx.h` 在 TCLOpenSource mt9653
tree 中未找到（`drvXC_HDMI_Internal.h` 可下载）。后续需要用二进制补全类型。

### 1.2 kdrv_xc 模块

`analysis/kdrv_xc-7.4.ko` 是 vendor `kdrv_xc`（srcversion
`533BB7E5866E52F63B9ACCB`）的 7.4 ABI 版本。HDMI 相关符号共 65 条，包括：

```text
KDrv_HDMI_RX_*      27 个
MHal_HDMI_RX_*      约 15 个
KHal_HDMI_RX_*      约 8 个
KDrv_XC_*Hdmi*/CFD  若干
KHal_XC_*Hdmi*      若干
```

反汇编文件位于 `analysis/hdmi-rx/reverse/`。

## 2. XC 寄存器访问规则

`mstar_pm_base = ioremap(0x1f000000)`（主线/display-db537 已确认），因此：

```text
MHal_XC_R2BYTE(addr)       -> *(u16 *)(0x1f000000 + 2*addr)
MHal_XC_R2BYTEMSK(addr,m)  -> (read16(addr) & m)
MHal_XC_W2BYTE(addr,val)   -> *(u16 *)(0x1f000000 + 2*addr) = val
MHal_XC_W2BYTEMSK(addr,val,mask)
  -> read16(addr); new = (old & ~mask) | (val & mask); write16(addr,new)
```

`MHal_XC_R2BYTE` 对 sub-bank 地址会走 `MHal_XC_RIU_CheckSubBankMode`。

### KHal_HDMI_RX_Init

反汇编得到 6 次 `MHal_XC_W2BYTEMSK(addr, value=0x8000, mask=0x8000)`
（设置 bit15）：

```text
addr 0x00171316 -> 0x1f2e262c
addr 0x00171716 -> 0x1f2e2e2c
addr 0x00171b16 -> 0x1f2e362c
addr 0x00171f16 -> 0x1f2e3e2c
addr 0x00353ea2 -> 0x1f6a7d44
addr 0x00361ea2 -> 0x1f6c3d44
```

### MHal_HDMI_RX_GetInputPort

```text
read16(0x33df30) & 0x0c >> 2
实际地址 0x1f67be60，bits[3:2] 为 input port。
```

### MHal_HDMI_RX_GetHDMIVersion

表在 `.rodata+0x7ed0+0x20`：

```text
port 0/默认: add 0x3511ae -> 0x1f6a235c
port 1:      add 0x3511be -> 0x1f6a237c
port 2:      add 0x3511ce -> 0x1f6a239c
port 3:      add 0x3512ae -> 0x1f6a255c
```

读 mask 0x1 与 0xf，按 0..6/0xf0..0xf2 返回 HDMI version enum。

### MHal_HDMI_RX_GetPacketOffset

表 `.rodata+0x7ed0` 前 4 项为 `4, 8, 0xc, 0`（端口 1/2/3）。

### MHal_HDMI_RX_QueryPacketReceiveStatus

实际寄存器（由 addr 换算）：

```text
0x173004 -> 0x1f2e6008, mask 0x4000
0x173002 -> 0x1f2e6004, mask 0x80
0x171320 -> 0x1f2e2640, mask 0x10
```

port 1 分支使用表项 4：`0x171324`、`0x17131a`（实际 `0x1f2e2648/0x1f2e2634`）；
port 2 分支使用 `0x353d02/0x353d04/0x353ea2`（实际
`0x1f6a7a04/0x1f6a7a08/0x1f6a7d44`）；port 3 分支使用
`0x361d02/0x361d04/0x361ea2`（实际 `0x1f6c3a04/0x1f6c3a08/0x1f6c3d44`）。
函数结果写入 `.bss+0x112b8` 的 6 字节状态。

### GetVsifRegBaseAddr

`MHal_HDMI_RX_GetVsifRegBaseAddr` 先读 input port，再用 `.rodata` 表选择
VSIF 基址；可见的基址编码有：

```text
0x173200 / 0x173220 / 0x173240 / 0x173260
0x353f00 / 0x353f20 / 0x353f40 / 0x353f60
```

（实际地址按 `+0x1f000000 + 2*addr` 换算；port 2/3 与 HDMI2 版本另有
`+0xe000` 条件。）

## 3. 已反汇编的首批函数

### 3.1 KDrv_HDMI_RX_Init

- 取 `.bss+0xa818` 的全局 HDMI RX 状态；
- 清零多组端口数组（5 项 × 0x3c；0xa80..0xcc0 的 0x240 字节；
  +0x470 起 0x58 字节；+0x18 字、+0x1c 半字等）；
- 调用 `KHal_HDMI_RX_Init`。

### 3.2 KDrv_HDMI_RX_UpdateHDMIInfo

- 输入 port 和 force 标志；
- 从 `.bss+0xa818` 端口区读取状态；
- 调用 `KDrv_XC_SetHdmiHdr10PlusVsif`、
  `KDrv_XC_CFDControlGetHdmi`/`SetHdmi`、
  `KDrv_HDMI_RX_GetColorRange`、`KDrv_XC_UpdateHdrType`；
- `CheckHDMIParamInfoChange` 与 `CheckHdrMetadata` 是后续 HDR/CFD 状态入口。

### 3.3 颜色/包查询

- `GetColorFormat`：`[state+4] != 0` 时按 `[state+6]`（0..7）查
  `.rodata+0x6370` 表；表值 `0,1,2,3,4,4,4,4`，默认 5；
- `GetColorRange`：先取 ColorFormat，按 0..4 分支；使用 `state+9`/`+10`；
  默认 2；
- `GetColorDepth`：调用 `MHal_HDMI_RX_GetInfoFrame(3, buffer, 0)`，
  取 `buffer[1]&0xf`，映射 0xc/0xa/0x10/8；
- `GetPacketReceiveStatus`：从全局状态复制 6 字节；
- `GetEmPacket`：调用 `KHal_XC_GetHdmiEmpDmaInfo`、
  `MHal_HDMI_RX_GetInputPort`、`MHal_XC_R2BYTE*` 读取 EMP DMA；
- `FireCfd`：调用 `KDrv_XC_CFD_Fire`、动态缩放状态、
  `KHal_XC_GetAutoDownloadCaps`/`ConfigAutoDownloadIndexInfo`；
- `UpdateCfdSetting`：调用 `KDrv_XC_CFDControlGetHdmi`、`CFD_Set*`、
  `CFD_Wrapper_UpdateControlPointStatus`、HDR10+ getter/exists。

### 3.4 共享内存/EDID

- `KDrv_XC_CFD_Wrapper_SetHDMIEDIDInfo` 与 `SetHDMIInfoFrameInfo`
  只做 `memcmp/memcpy` 的表维护，不直接写寄存器；
- `KDrv_XC_SetHdmiShareMemInfo` 根据 crate 状态调用
  `KHal_XC_StartEmpDma/StopEmpDma`；
- `KHal_XC_SetHdmiShmInfo` 调用 `ioremap/KHal_XC_ConfigEmpDma`
  建立 HDMI 共享内存的 EMP DMA 映射（0xf94 字节，含 `pfn_valid`）。

## 4. 剩余逆向清单

1. `KDrv_HDMI_RX_CheckHdrMetadata`（0x759f8，0x758）
2. `KDrv_HDMI_RX_UpdateCfdSetting`（0x761c8，0x1fc）完整字段
3. `KDrv_HDMI_RX_FireCfd`（0x75170，0x1a8）CFD 触发寄存器
4. `KDrv_HDMI_RX_UpdateHdrPath`（0x74b78，0x100）
5. `KDrv_HDMI_RX_GetEmPacket`（0x765ac，0x40c）
6. `KDrv_HDMI_RX_HdrSeamlessHandler`（0x76b40，0x444）
7. `KDrv_HDMI_RX_GetInfoFrame`/`MHal_HDMI_RX_GetInfoFrame`（0x894）
8. `KDrv_HDMI_RX_Set/GetSeamlessStatus`、`Reset`
9. `KDrv_XC_*Hdmi/CFD` 与 `KHal_XC_*Hdmi` 全量
10. `utpa2k` `MDrv_HDMI/MDrv_HDMI_EX/_mdrv_HDMI` 与
    `mdrv_hdmi.c` 逐函数映射（78 个源函数）
11. 与 mainline 连接：公开源码中 `MDrv_HDMI` 函数依赖的
    `drvXC_HDMI_if.h`/`mdrv_hdmirx.h` 结构补全

## 5. 当前状态

TV mainline #290，`de=1`。尚未完成全部 HDMI 函数逆向，也尚未把
HDMI/KDrv 代码移植进 mainline 视频捕获通路；goal 保持 active。
