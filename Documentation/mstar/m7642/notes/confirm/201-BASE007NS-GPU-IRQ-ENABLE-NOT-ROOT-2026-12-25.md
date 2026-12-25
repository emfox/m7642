# 201 · kbase IRQ mask 全开 + enable_irq 仍无 reset IRQ

kbase r16 测试：

- `kbase_pm_do_reset()` 中临时打开 `JOB_IRQ_MASK`/`MMU_IRQ_MASK` 全 1；
- `kbase_install_interrupts()` 在 `request_irq()` 后调用 `enable_irq()`；
- 仍然：

```text
GPU identified as 0x2 arch 7.4.0 r1p0 status 0
Reset interrupt didn't reach CPU. Check interrupt assignments.
Late backend initialization failed
```

mainline IRQ 状态：

```text
/proc/interrupts:
14: 0 0 0 0 GICv2 85 Level panfrost-gpu, panfrost-mmu, panfrost-job

/proc/irq/14:
smp_affinity = f
effective_affinity = f
```

vendor Android：

```text
85: 629 0 0 0 GICv2 85 Level mali.0, mali.0, mali.0
```

结论：

- 不是 GPU/JOB/MMU mask；
- 不是 IRQ disabled；
- 不是 GIC 没有注册 IRQ 14；
- 继续查 MStar IRQ route/PM 使能，或 GIC trigger/line 状态。

已恢复 Panfrost 绑定，TV 当前 mainline、p8 stock。目标 active。
