# 379 · XC SetInputSource_U2 与 SC ip input source 寄存器

## 1. 输入源切换函数

- `MApi_XC_SetInputSource`（0x1c21f8）：通过 `UtopiaIoctl` cmd=0x17 进入
  `MApi_XC_SetInputSource_U2`，参数为 source/index。
- `MApi_XC_SetInputSource_U2`（0x1c1810，0x98c）处理 source=w1、
  index=w2，主要调用：

```text
MDrv_XC_HDR_SetInputSource
MHal_XC_SetOfflineSource
MDrv_XC_IsFSSEnabled
MDrv_XC_CheckSubWinForFSS
MDrv_XC_SetNewModeInterlacedDetect
MDrv_SC_ForceInterlaceInPMode
Hal_SC_ip_set_user_def_interlace_status
MDrv_XC_SetFSSSource
MDrv_XC_SetIP1SignalSource
Hal_SC_ip_set_image_wrap / de_bypass_mode / input_sync_reference_edge /
  input_vsync_delay / de_only_mode / input_10bit / ms_filter /
  input_sync_sample_mode / post_glitch_removal / DE_Mode_Glitch /
  coast_input / coast_window
MDrv_XC_CFDControl
MDrv_ADC_SourceSwitch
Hal_SC_ip_set_input_source
```

这是完整显示输入源切换，不是只写 SC mux 的几项。

## 2. Hal_SC_ip_set_input_source

`Hal_SC_ip_set_input_source`（0x2abf90，0x238）参数：

```text
w1, w2, w3, w4, w5
```

组合值：

```text
w21 = (w1 & 7) | ((w2 & 7) << 4) | ((w3 & 3) << 8) |
      ((w4 & 1) << 10)
```

`MApi_XC_SetInputSource_U2` 对一般 source（不在 0x10..0x13）执行：

```text
MDrv_ADC_SourceSwitch(instance, 1)
Hal_SC_ip_set_input_source(instance,
    w1=0, w2=7, w3=0, w4=1, w5=2)
```

组合值：

```text
w21 = 0 | (7<<4) | (0<<8) | (1<<10) = 0x470
```

非 FSS/普通路径下，`Hal_SC_ip_set_input_source` 写：

```text
addr = _XC_RIU_BASE + 2 * (0x130304)
mask = 0xf888
value = 0x470
```

即物理寄存器：

```text
0x1f260608
```

## 3. mainline 实测

在完整 DIP/SC/DVI 序列基础上 RMW：

```text
old = devmem 0x1f260608 16
new = (old & 0x0777) | 0x470
devmem 0x1f260608 16 new
```

然后执行既有 SWReset/EnableIntr/ClearIntr/触发/100×轮询/CMA 检查。

结果：

```text
poll1..poll100 = 0
CMA_AFTER nz32 = 0
0x1f242c30..c90 = 0
0x1f2669b8 = 0x800
0x1f266c0c = 0x110
0x1f26780c = 0x110
de_stable = 1
```

已恢复 0x1f260608 及所有旧值，`de=1`，无 hang。

## 4. 结论

- 已定位显示输入源切换函数 `MApi_XC_SetInputSource_U2` 和底层
  `Hal_SC_ip_set_input_source` 的硬件寄存器（0x1f260608，mask 0xf888，
  HDMI 分支值 0x470）；
- 单写该寄存器不足以让 DIP 启动/出帧；
- 仍需配套：
  - `MDrv_XC_SetIP1SignalSource`；
  - `MDrv_XC_SetFSSSource`；
  - 多组 `Hal_SC_ip_set_*`；
  - DIP pipe/clock/stream 初始化；
- 当前 mainline 仍无 VOP/XC/VSS 完整驱动，单独补几个寄存器不够，
  需要按 `MApi_XC_SetInputSource_U2` 的完整顺序执行。

## 5. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧；
- HDMI RX `DE-stable=1`。
