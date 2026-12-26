# 372 · MDrv_XC_DIP_CaptureOneFrame 完整时序（反汇编）

## 1. 结论：之前 mainline 少了完整捕获时序

`MDrv_XC_DIP_CaptureOneFrame`（0x172a38，0x9c）反汇编完整流程：

```text
x20 = instance (x0)
w21 = pipe (w1)
w19 = 100

HAL_XC_DIP_SWReset(instance, pipe)
HAL_XC_DIP_CpatureOneFrame2(instance, pipe)

loop:
  status = HAL_XC_DIP_GetIntrStatus(instance, pipe) & 0xffff
  if (status != 0):
      HAL_XC_DIP_ClearIntr(instance, pipe)
      return 1
  MsOS_DelayTask(1)          // w0=1; ~1ms 轮询间隔
  w19--
  if (w19 != 0) goto loop
return 0
```

即最多 100 次、每次 `MsOS_DelayTask(1)` 的中断状态轮询；成功必须
`ClearIntr`。

而之前 mainline 实验只做了：

- 写一些 DIP 控制位/状态；
- 写 `0x1f267c14=2` 单次触发候选；
- 读取状态；
没有：

- 调用/模拟 `HAL_XC_DIP_SWReset`；
- 执行 `HAL_XC_DIP_CpatureOneFrame2` 的完整寄存器写序列；
- 循环 `HAL_XC_DIP_GetIntrStatus` 并 `MsOS_DelayTask(1)`；
- 成功时 `HAL_XC_DIP_ClearIntr`。

## 2. 同时确认的 SetBase0 写入

上次对 `HAL_XC_DIP_SetBase0` 的实际调用（instance 和参数来自 perf）：
调用参数 `x1=0x26b3a000`, `x2=0x26bb8900`, `x3=0` 后：

```text
0x1f266c40 = 0x9d00
0x1f266c44 = 0x0135
```

即 `0x26b3a000 / 0x20 = 0x1359d00` 的低/高 16 位。

因此：

- `SetBase0` 的目标寄存器确实是 `0x1f266c40/44`；
- 之前 mainline 写 CMA PA/0x20 到该寄存器是正确的；
- 问题不在基址，而在完整捕获时序/其余 DIP 寄存器序列。

## 3. HAL_XC_DIP_CpatureOneFrame2

`HAL_XC_DIP_CpatureOneFrame2`（0x203550，0xcfc）内部包含大量：
- `strh` RMW；
- 分支（pipe=0/1/2）；
- `MsOS_DelayTask`；
- DIP 寄存器 0x266/267/242/... 窗口写入。

下一步直接从该函数按 pipe0 分支逐条还原写寄存器/写值/延时，不再
使用 perf/探测模块。

## 4. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 未加载；
- 无 DIP 帧；
- 已确认参数：SetBase0 帧 PA、SetMux 7/0x1c、SetWinProperty
  480x270、CaptureOneFrame pipe0；
- 关键缺口已明确为完整捕获时序和 CpatureOneFrame2 寄存器序列。

## 5. 下一步

1. 从 `HAL_XC_DIP_CpatureOneFrame2` 提取 pipe0 的写序列（地址、值、
   掩码、顺序、延时）；
2. 与 `HAL_XC_DIP_SWReset`、`GetIntrStatus`、`ClearIntr` 组合成完整
   mainline 捕获流程；
3. 重新加载 CMA 后执行完整序列并检查帧。
