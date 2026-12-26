# 361 · _XC_Device_Offset=0、_XC_RIU_BASE=0xffffff800a000000（Android 实测）

## 1. 运行时结果

Android 当前 boot：

```text
utpa2k Live 0xffffff800112c000
_XC_Device_Offset = 0
_XC_RIU_BASE     = 0xffffff800a000000
_XC_Device_Offset literal address = 0xffffff80026ffbe8
```

（模块基址每次启动可变化；此前 boot 曾为 0xffffff800112e000，
再前次为 0xffffff8000000000，因此必须运行时取 base。）

## 2. 对 SetBase0 的影响

`HAL_XC_DIP_SetBase0` 的地址公式：

```text
addr = _XC_RIU_BASE + 2 * ((DeviceOffset << 8) + 0x133620)
```

实测 `_XC_Device_Offset=0`，因此 0x133620 窗口对应：

```text
0x1f266c40 / 0x1f266c44
```

此前已在 mainline 将 CMA PA/0x20 写入这些候选寄存器并执行 DIP
idle/active+HDMI3 DVI/SC+触发测试，仍无帧。因此可以排除
`_XC_Device_Offset` 未知/非零导致地址错误的问题。

## 3. 当前判断

- DIP 窗口基址地址并非当前主要障碍；
- 无帧更可能由：
  1. `HAL_XC_DIP_CpatureOneFrame2` 完整内部寄存器序列未模拟；
  2. DIP 捕获目标需通过 MPool/MMA/IOMMU 映射，CMA 物理地址不是
     有效目的地址；
  3. DIP window/format/source 的完整配置未补齐；
- Android MI_CAP 的 ftrace 调用链已证明其走
  `CapOneFrame -> MDrv_XC_DIP_CaptureOneFrame -> HAL_XC_DIP_SWReset +
  CpatureOneFrame2`，并需要约 30 次中断状态轮询。

## 4. 当前状态

- TV mainline #290，`de=1`；
- 重启后 cma_probe 未加载；
- 尚未获得 DIP 帧；
- mainline 视频捕获未实现。

下一步优先解决 MPool/IOMMU 或完整 `CpatureOneFrame2` 序列，而非继续
猜测 SetBase0 地址。
