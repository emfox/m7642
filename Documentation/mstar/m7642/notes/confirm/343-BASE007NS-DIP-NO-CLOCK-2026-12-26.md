# 343 · mainline 无 DIP clock；DIP 使能仍需 vendor init

## 1. 源码/时钟搜索

搜索：

```text
mainline drivers/gpu/drm/mstar   -> 无 DIP
mstar-4.9 drivers                -> 只有 MIU client 名称
mstar-mboot bsp/k2               -> 无 DIP clock 定义
```

因此 mainline 当前没有 DIP 时钟/电源初始化代码；DIP 寄存器写入被忽略
（回读 0）与此一致。

## 2. 已确认 DIP 使能入口

```text
DIPIoctl
  -> MDrv_XC_DIP_EnableCaptureStream (0x172970)
  -> HAL_XC_DIP_EnableCaptureStream (0x2135a8)

MDrv_XC_DIP_ConfigPipe_U2 (0x174760)
  pipe 2 -> HAL_XC_DIP_Enable(w1=0)
  pipe 3 -> HAL_XC_DIP_Enable(w1=1)

HAL_XC_DIP_Enable (0x210158)
  -> 在 DIP 寄存器中置 bit 0x400

HAL_XC_DIP_SetPowerState (0x20f030) = stub 返回 1
```

## 3. 时钟状态读取

```text
_MHal_DIP_Get_EngineClock (0x1ff078)
_MHal_XC_DIP_MVOPClkSupportCheck (0x1ff1f0)
HAL_XC_DIP_Check_Clock (0x20f610)
```

这些函数读取 DIP 时钟选择（0x1c00等位）和时钟状态，不是时钟门控写。

## 4. 当前结论

- mainline 没有 DIP clock 初始化；
- 即使写入 Android active 的 `0x1f242c30..c90=0x7f8` 也不会被硬件接受；
- DIP 使能需要补：
  1. DIP block 时钟/电源门控；
  2. `HAL_XC_DIP_Enable` 对应的 bit 0x400 配置；
  3. `DIPIoctl`/`MDrv_XC_DIP_EnableCaptureStream` 初始化路径；
  4. 缓冲区/MMA/MPool 映射。
- `HAL_MFD_MVOPDIP_Enable` 仅属于 MFD 路径，不能作为 MI_CAP DIP 使能。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
