# 364 · perf hardware breakpoint 抓到 HAL_XC_DIP_SetBase0 参数（帧 PA）

## 1. perf breakpoint 方法

构建 Android NDK 程序 `perf_bp`：

- 从 `/proc/modules` 读取当前 `utpa2k` 基址；
- 对每个 online CPU 以 system-wide（`pid=-1, cpu=c`）打开
  `PERF_TYPE_BREAKPOINT`；
- `bp_type=HW_BREAKPOINT_X`、`bp_len=4`；
- 采样 `PERF_SAMPLE_REGS_INTR`，位掩码取 x0-x3；
- 运行 MI_CAP（micap_server）；
- 解析 ring buffer 的 `PERF_RECORD_SAMPLE`。

**perf_event_paranoid=3** 时 root 仍可打开 system-wide 内核断点；
此次 4 个 CPU 全部打开成功。

## 2. 实测参数

断点设在 `HAL_XC_DIP_SetBase0`：

```text
base = 0xffffff800112e000
off  = 0x208ff8
bp   = 0xffffff8001336ff8
```

抓到 16 个样本（示例）：

```text
x0 = 0xffffffc04aaf3800    (instance)
x1 = 0x26b3a000            (帧物理地址)
x2 = 0x26bb8900
x3 = 0x0
```

`0x26b3a000` 正是 Android MI_CAP 成功捕获时报告的帧物理地址。

## 3. 结论

- `HAL_XC_DIP_SetBase0` 的 **x1 是帧物理地址**，不是 MPool BA/IOMMU
  地址；
- 因此 mainline 把 CMA PA 作为窗口基址本身方向是对的；
- mainline CMA 捕获无帧不再是“PA 应为 BA”的问题，更可能是：
  1. 还需要其余 `SetWindow`/`SetWinProperty` 参数；
  2. `SetBase0` 写入的寄存器/格式未完全模拟；
  3. DIP capture 中断/轮询/其他寄存器序列未完成；
- perf breakpoint 已证明是抓取 DIP 函数参数的有效手段。

## 4. 当前状态

- TV mainline #290，`de=1`；
- 重启后 cma_probe 未加载；
- 无 DIP 帧；
- 下一步可用同一 perf 程序抓取：
  - `HAL_XC_DIP_SetMux` 参数；
  - `HAL_XC_DIP_SetWinProperty` / `SetWindow` 参数；
  - `HAL_XC_DIP_SetOutputCapture` 参数；
  以还原完整 DIP 窗口/捕获配置。
