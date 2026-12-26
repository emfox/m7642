# 342 · DIP 写入被忽略；DIP 使能/捕获入口定位

## 1. mainline DIP 写入试验

mainline #290，`de=1`，写入：

```text
0x1f242c30 = 0x7f8
0x1f242c50 = 0x7f8
0x1f242c70 = 0x7f8
0x1f242c90 = 0x7f8
```

回读全部仍为 `0`，`de=1`，系统无 hang。说明 DIP 时钟/电源未打开，
或寄存器处于复位/未使能的 DIP block。

## 2. DIP 相关函数定位

### DIPIoctl

`DIPIoctl` 中有多处：

```text
bl MDrv_XC_DIP_EnableCaptureStream (0x172970)
```

接收 DIP 用户/内核 ioctl，进入捕获流使能/复位/中断路径。

### MDrv_XC_DIP_EnableCaptureStream（0x172970）

- 取 semaphore/mutex；
- enable 时：`HAL_XC_DIP_EnableCaptureStream`；
- 反之：`HAL_XC_DIP_GetIntrStatus` / `HAL_XC_DIP_ClearIntr` /
  `HAL_XC_DIP_SWReset` / `HAL_XC_DIP_EnableCaptureStream`；
- 其中 `HAL_XC_DIP_EnableCaptureStream` 是 0x2135a8（0xca8 字节，大函数）。

### MDrv_XC_DIP_ConfigPipe_U2（0x174760）

按 w3（pipe）分支：

```text
w3 == 2 -> HAL_XC_DIP_Enable(instance, w1=0)
w3 == 3 -> HAL_XC_DIP_Enable(instance, w1=1)
其它    -> 返回 0
```

`HAL_XC_DIP_Enable`（0x210158，0x14c）在 w1=0 时对 DIP 相关寄存器
做 bit `0x400` 的置位 RMW（涉及 0x133xxx/0x266xxx/0x267xxx 等窗口），
是 DIP 使能候选。

### DIP 电源/时钟

```text
MDrv_XC_DIP_Set_PowerState (0x174628)
  -> HAL_XC_DIP_Set_PowerState (0x20f030，stub 返回 1)

_MHal_DIP_Get_EngineClock (0x1ff078)
  -> 读时钟选择位（0x1c00 等），返回 clock KHz/状态

_MHal_XC_DIP_MVOPClkSupportCheck (0x1ff1f0)
HAL_XC_DIP_Check_Clock (0x20f610)
```

`HAL_MFD_MVOPDIP_Enable`（0xebcd8）只在 MFD 路径
（`MDrv_MFD_MVOPDIP_SetMfdecInfo`）调用，按 domain 写
`base+0x45bc0 bit0` 或 `base+0x2950 bit0 / +0x289c bit4`，不是 MI_CAP
DIP 捕获路径。

## 3. 当前判断

- mainline DIP block 未初始化/未使能，因此 `0x1f242c30` 等写入无效；
- 使能入口应在 `HAL_XC_DIP_Enable` / `MDrv_XC_DIP_ConfigPipe_U2` 或
  DIP 时钟使能路径，而不是直接写 `0x1f242c30`；
- `HAL_XC_DIP_Enable` 的具体 w1/pipe 与寄存器窗口需继续映射；
- DIP 捕获流需要 `HAL_XC_DIP_EnableCaptureStream` 及缓冲区/中断配合。

## 4. 下一步

1. 反汇编 `HAL_XC_DIP_Enable` 的 register base 和 0x400 写点；
2. 找到 DIP `MVOP` clock enable（可能在 SC clock/CLKGEN 或
   `HAL_XC_DIP_Check_Clock` 相关路径）；
3. 在 mainline 使能 DIP block 后再试写 0x1f242c30；
4. 继续 DIP/DWIN 捕获和 mainline 视频帧验证。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
