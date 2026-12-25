# 228 · reset 等待期间轮询 GIC pending，始终为 0

上一轮在失败后读 GICD_ISPENDR2 可能被 kbase_pm_disable_interrupts() 影响，
所以本轮在 insmod 的 reset 等待过程中轮询：

```text
insmod ... &
while insmod running:
    devmem 0x16001208
```

结果 37 次采样全部：

```text
0x00000000
```

同时 kbase 的错误分支说明 GPU_IRQ_RAWSTAT.RESET_COMPLETED 已置位：

```text
Reset interrupt didn't reach CPU. Check interrupt assignments.
```

因此可以确定：

- GPU 已完成 reset 并产生 raw IRQ；
- 整个等待期间 GICD_ISPENDR2 的 hwirq85 都没有 pending；
- GIC enable/level/target 正常；
- 不是失败后才被 mask 掉的假象；
- GPU IRQ 到 GIC 的 line/route 确实缺失。

下一步只查 MStar 板级 GPU IRQ route/mux。

TV 已恢复正常 mainline，Panfrost/DRM 正常。目标 active。
