# 203 · kbase IRQ edge trigger 也无效

在 kbase `assign_irqs()` 中把 `IRQF_TRIGGER_HIGH` 改成 `IRQF_TRIGGER_RISING`，重新构建并加载 MStar kbase：

```text
GPU identified as 0x2 arch 7.4.0 r1p0 status 0
Reset interrupt didn't reach CPU
Late backend initialization failed
probe with driver mali failed with error -22
```

因此 IRQ 失败已排除：

- GPU/JOB/MMU mask 未开；
- IRQ disabled；
- level-high vs edge trigger；
- GIC 线路没有注册 / affinity 问题。

vendor Android 同一 hwirq 85 正常计数，mainline 不计数。下一步只能是 MStar GPU IRQ route / PM 使能寄存器差异。

已恢复 Panfrost 绑定，TV mainline，p8 stock；目标 active。
