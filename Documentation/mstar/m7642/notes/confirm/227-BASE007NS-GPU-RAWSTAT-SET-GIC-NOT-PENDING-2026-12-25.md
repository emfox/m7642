# 227 · 关键修正：GPU reset RAWSTAT 已置位，但 GIC 未 pending

`kbase_pm_do_reset()` 逻辑：

```c
if (kbase_reg_read(GPU_IRQ_RAWSTAT) & RESET_COMPLETED)
    dev_err("Reset interrupt didn't reach CPU ...");
```

只有 GPU_IRQ_RAWSTAT.RESET_COMPLETED 已置位时才会打印这个错误。因此：

```text
GPU 已经完成 reset，并且已经在 GPU 内部把 IRQ raw status 置起
但 GICD_ISPENDR2 = 0，CPU 没收到
```

同时 GIC 侧：

```text
GICD_ISENABLER2 bit21 = 1
GICD_ICFGR3 level
GICD_ITARGETSR CPU0
```

因此当前不是 GPU 内部不产生 IRQ，而是 **GPU IRQ 输出到 GIC 的 line/route 没有到达 GIC**。

另外按上游已知竞态修复，把 `GPU_IRQ_MASK=RESET_COMPLETED` 提前到
`GPU_COMMAND_SOFT_RESET` 之前测试，仍无变化；说明不是这两个写入的竞态。

下一步应查 MStar 板级是否还有 GPU IRQ mux/route 使能，或 GIC SPI 53
是否实际对应 GPU。

TV 已恢复正常 mainline，Panfrost/DRM 正常。目标 active。
