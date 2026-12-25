# 202 · kbase IRQ 排查结论：mask/disabled 都已排除

到目前为止，kbase r16 的 reset IRQ 失败已排除：

```text
GPU_IRQ_MASK/JOB_IRQ_MASK/MMU_IRQ_MASK 全开
request_irq 后显式 enable_irq
IRQ 14 已由 Panfrost/kbase 注册
smp_affinity/effective_affinity = f
GIC 线路为 GICv2 85 Level
```

但仍：

```text
Reset interrupt didn't reach CPU
Late backend initialization failed
probe failed with error -22
```

而 vendor Android 同一 hwirq 85 计数正常：

```text
85: 629 0 0 0 GICv2 85 Level mali.0, mali.0, mali.0
```

下一步必须直接对比 MStar PM/IRQ route 寄存器（不是 GPU mask），重点：

- vendor Android 启动后与 mainline 的 MStar PM 寄存器差异；
- MStar IRQ route / GIC trigger；
- GPU power_on 是否漏了 IRQ 使能位；
- 必要时用 Android root loop（`probeRW`）读取 vendor 侧 PM/IRQ 寄存器。

已恢复 Panfrost 绑定，TV 当前 mainline、p8 stock。目标 active。
