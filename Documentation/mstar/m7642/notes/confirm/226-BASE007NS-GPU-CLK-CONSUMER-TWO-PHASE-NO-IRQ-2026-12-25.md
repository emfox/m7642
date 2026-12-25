# 226 · clk consumer + 两阶段 PM RMW 仍无 IRQ

在已修复 vendor 两阶段 RMW 的基础上，重新给 kbase platform 加回：

```text
of_clk_get()
clk_prepare_enable()
```

并用当前两阶段 RMW 执行 init/power_on。

结果仍：

```text
GPU identified as 0x2 arch 7.4.0 r1p0 status 0
Reset interrupt didn't reach CPU
Late backend initialization failed
```

因此：

- 不是 GPU clock consumer 没 enable；
- 不是 PM RMW 的单次/两阶段差异；
- 不是 power_on 回调是否在 reset 前执行；
- 仍指向 GPU 内部 IRQ 输出/状态。

已撤销 clk consumer，TV 恢复正常 mainline，Panfrost/DRM 正常。目标 active。
