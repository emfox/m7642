# 216 · kbase platform 加回 clk consumer 仍无 reset IRQ

在 exact platform/PM 基础上，给 kbase platform 加回：

```text
of_clk_get(kbdev->dev->of_node, 0)
clk_prepare_enable()
```

以模拟 vendor 始终开启 GPU clock 的状态。

kbase 仍未得到 reset IRQ：

```text
GPU identified as 0x2 arch 7.4.0 r1p0 status 0
Reset interrupt didn't reach CPU
Late backend initialization failed
```

所以：

- 不是 clk provider 没消费者/clock 没 enable；
- 不是 PM 11 状态值；
- 不是 GIC enable/target/trigger；
- GPU 内部仍未拉高 IRQ。

已恢复 TV normal mainline，Panfrost/DRM 正常。目标 active。
