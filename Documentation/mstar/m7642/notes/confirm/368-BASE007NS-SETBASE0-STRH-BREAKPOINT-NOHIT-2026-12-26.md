# 368 · SetBase0 内部 strh 指令 perf 断点未命中

## 1. 目标

在 `HAL_XC_DIP_SetBase0` 内确认实际写入地址，反汇编 pipe0 路径：
- `SetBase0` 入口此前 perf 命中，x1=0x26b3a000、x2=0x26bb8900、x3=0；
- 反汇编 `SetBase0` 显示 pipe0 路径在 `0x2090b8` 执行
  `strh w3,[x0,x5]`，计算目标是 `0x133620` 窗口；
- 理论预期 x0=0x266c40，x5=_XC_RIU_BASE。

## 2. 实测

用 `perf_bp 0x2090b8 1`（base+0x2090b8）设系统级执行断点：

```text
base=0xffffff800112e000
bp=0xffffff80013370b8
opened_cpus=4
samples=0
```

没有样本。

## 3. 结论

- `HAL_XC_DIP_SetBase0` 函数入口断点可命中，但内部 `0x2090b8` 的
  `strh` 指令断点未命中；
- 可能：
  1. 本次 MI_CAP 的 SetBase0 走其他分支（x1/x2 对齐检查走 2096f4/2095b8
     等）；
  2. perf hardware breakpoint 对非函数入口指令未触发，或运行路径不经过；
  3. base+0x2090b8 地址在特定模块加载变化下有误。
- 因此没有通过该方式确认最终写入的具体寄存器和值。

## 4. 当前状态

- TV mainline #290，`de=1`；
- 重启后 cma_probe 未加载；
- 无 DIP 帧；
- SetBase0 entry args 已确认（x1=0x26b3a000 帧 PA、x2=0x26bb8900、x3=0）。

## 5. 后续

- 可改用 perf 断点抓 `HAL_XC_DIP_CpatureOneFrame2`/`MDrv_XC_DIP_CaptureOneFrame`
  入口参数，确认 pipe/捕获路径；
- 或继续从反汇编精确推导 SetBase0 其他分支；
- 最终仍需还原完整 DIP capture 序列并在 mainline 验证帧。
