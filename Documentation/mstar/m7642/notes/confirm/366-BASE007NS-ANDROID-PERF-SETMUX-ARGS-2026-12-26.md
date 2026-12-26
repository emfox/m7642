# 366 · perf 抓到 HAL_XC_DIP_SetMux 参数（source=7, dest=0x1c）

## 1. SetMux 参数

`HAL_XC_DIP_SetMux`（0x206850）system-wide breakpoint 抓到：

```text
x0 = 0xffffffc03f6d5900  (instance)
x1 = 7                   (source)
x2 = 0x1c                (destination 字段)
x3 = 0                   (pipe/mode)
x4 = 0xffffff80091cdc50
x5 = 0
x6 = 0
x7 = 0
```

## 2. 与寄存器对应

由 `HAL_XC_DIP_SetMux`（w3=0）的反汇编：

```text
0x1f205c08 = (old & 0x0f) | (w1 << 4)
0x1f201764 = (old & 0xffc3) | (w2 & 0x3c)
```

代入 w1=7、w2=0x1c：

```text
0x1f205c08 高 nibble = 7   -> Android 实测 0x77
0x1f201764 bits2..5 = 0x1c -> Android 实测 0x11c
```

完全一致。mainline 之前写入的 SC mux 值（0x610/0x77/0x4/0x11c）与
Android 真实路径一致。

## 3. 汇总已抓到的 DIP 参数

```text
HAL_XC_DIP_SetBase0:
  x1 = 0x26b3a000  (帧 PA)

HAL_XC_DIP_SetMux:
  x1 = 7, x2 = 0x1c, x3 = 0

HAL_XC_DIP_SetWinProperty:
  x1 = 1, x2 = 480, x3 = 480, x4 = 270, x5 = 129600, x6 = 6

HAL_XC_DIP_SetOutputCapture:
  x1 = 1 (enable), x2 = 0

MDrv_XC_DIP_SetWindow:
  x1 = 0xffffffc064052804 (结构指针), x2 = 0x3d
```

## 4. 当前判断

- SC mux 值、480x270 窗口、SetBase0 帧 PA、SetOutputCapture enable 都已
  由 perf 断点确认；
- mainline 之前写入这些值仍无帧，问题更可能在：
  1. DIP 窗口结构（SetWindow/SetWinProperty）对应寄存器的完整状态；
  2. DIP 输出捕获目标/中断状态与 `CpatureOneFrame2` 的完整序列；
  3. mainline 没有对应 Android 的 DIP/MPool/IOMMU 预映射；
- perf 已提供继续获取窗口结构参数的手段。

## 5. 当前状态

- TV mainline #290，`de=1`；
- 重启后 cma_probe 未加载；
- 无 DIP 帧；
- 下一步：在 perf 抓到 `MDrv_XC_DIP_SetWindow` 的 x1 结构指针同一次 boot
  中，用 Android 模块读取该结构并还原完整窗口寄存器配置。
