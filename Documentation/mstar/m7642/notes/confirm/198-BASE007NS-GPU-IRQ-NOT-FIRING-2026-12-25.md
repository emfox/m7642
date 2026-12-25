# 198 · GPU IRQ 在 mainline 不触发（关键线索）

mainline `/proc/interrupts`：

```text
14: 0 0 0 0 GICv2 85 Level panfrost-gpu, panfrost-mmu, panfrost-job
```

厂商 Android：

```text
85: 648 0 0 0 GICv2 85 Level mali.0, mali.0, mali.0
```

结论：

- 两边使用的硬件 GIC IRQ 都是 **hwirq 85**（DT `GIC_SPI 53` 映射到它）；
- 厂商 Android 的 GPU IRQ 能正常计数；
- mainline 目前 GPU IRQ 计数始终为 0。

这很可能是两个问题的共同根因：

1. kbase probe：
   ```text
   GPU identified as 0x2 arch 7.4.0 r1p0 status 0
   Reset interrupt didn't reach CPU. Check interrupt assignments.
   ```
   GPU 已经置起 `GPU_IRQ_RAWSTAT` 的 RESET_COMPLETED，但 CPU 没收到 IRQ。
2. Panfrost job：
   ```text
   status=0x8 ACTIVE
   GPU_INT raw=0x200  stat=0
   ```
   job 也一直等不到完成中断。

下一步应检查：

- GPU `GPU_IRQ_MASK` 是否真的写入；
- mainline 的 IRQ trigger/line mask 是否与 vendor 不同；
- MStar PM/IRQ route 是否在 mainline 漏了使能；
- 对比 Android vendor 的 GPU_IRQ_MASK/IRQ route 寄存器。

本轮没有修改 mainline 镜像；TV 当前 Android，目标 active。
