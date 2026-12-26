# 303 · 路线1：DIP HAL 直接 RIU 寄存器证据

## 1. 直接 RIU 的 DIP 源配置

`utpa2k` 的 `HAL_XC_DIP_SelectSourceScanType`（0x2042f0）反汇编显示
它直接访问 `_XC_RIU_BASE`（物理基址 0x1f000000）：

```text
w2=0:
  base + 0x266000 + 0xc04  -> 0x1f266c04   bit15
w2=1:
  base + 0x267000 + 0x604  -> 0x1f267604   bit15
w2=2:
  base + 0x267000 + 0x804  -> 0x1f267804   bit15
```

这些是 DIP 源扫描类型（scan type）配置寄存器。`HAL_XC_DIP_SetSourceInfo`
（0x210318）和 `HAL_XC_DIP_SetHDMIInfo`（0x21c018）是软件源信息表拷贝
（`_XC_RIU_BASE+0x2a0`/`+0x250` 的索引表），不直接写 RIU。

## 2. 直通路径确认

```text
MApi_XC_DIP_CapOneFrameFast
  -> UtopiaIoctl(cmd=0xb)

MDrv_XC_DIP_CaptureOneFrame
  -> HAL_XC_DIP_SWReset
  -> HAL_XC_DIP_CpatureOneFrame2
  -> HAL_XC_DIP_GetIntrStatus
  -> HAL_XC_DIP_ClearIntr
```

`HAL_XC_DIP_*` 在 `utpa2k` 中，直接访问 RIU；因此 mainline 不需要先实现
完整的 Utopia/xcker，至少 DIP 的寄存器访问路径可以从 `utpa2k` 的 HAL
函数逐条提取。

## 3. 仍需解决的 DIP 配置

`MI_CAP` 的初始化/捕获还调用大量 HAL：

```text
HAL_XC_DIP_Init                 0x210eb0
HAL_XC_DIP_SetWinProperty       0x214288
HAL_XC_DIP_SetOutputCapture     0x20c118
HAL_XC_DIP_SetDataFmt           0x204918
HAL_XC_DIP_SetWindow            0x...
HAL_XC_DIP_SetDIPRProperty      0x20d168
HAL_XC_DIP_EnableCaptureStream  0x2135a8
HAL_XC_DIP_CpatureOneFrame2     0x203550
```

下一步需继续反汇编这些函数，提取 RIU 写序列/参数结构，并在 mainline
写最小 DIP 捕获测试模块。

## 4. 重要语义

`MI_CAP` 是**屏幕捕获**语义：Android 上通过 `MI_DISP` 把 HDMI3 输入送到显示，
再用 DIP 抓显示输出。因此 mainline 要捕获 HDMI3，除了 DIP 捕获部分，还需要
**MI_DISP/XC 的 HDMI 输入到 VOP 路由**；这是第二条大的逆向工作线。

## 5. 当前状态

- mainline #290，HPD/EDID/PHY/PM 初始化、真实 HDMI3 盒子 port0 DE=1；
- mainline 视频捕获尚未实现；
- 路线 1 继续：从 `HAL_XC_DIP` 寄存器/hardware 路径向 mainline 移植 DIP；
- 不使用 Android 混合方案作为完成依据。
