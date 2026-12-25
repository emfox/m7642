# 200 · kbase JOB/MMU mask 全开仍无 reset IRQ（mask 非根因）

在 r16 `kbase_pm_do_reset()` 里，除 vendor 的：

```text
GPU_IRQ_MASK = RESET_COMPLETED
```

外，临时加：

```text
JOB_IRQ_MASK = 0xffffffff
MMU_IRQ_MASK = 0xffffffff
```

MStar 版 kbase 加载后仍：

```text
GPU identified as 0x2 arch 7.4.0 r1p0 status 0
Reset interrupt didn't reach CPU. Check interrupt assignments.
Late backend initialization failed
probe failed with error -22
```

结论：

- 不是 GPU/JOB/MMU interrupt mask 位没开；
- 硬件 GIC IRQ85 在 Android 上正常计数，mainline 计数为 0；
- 需要继续核对 IRQ route / GIC trigger / MStar PM 对 IRQ 的使能，而不是继续改 mask。

已恢复 Panfrost 绑定，TV 当前 mainline、p8 stock。目标 active。
