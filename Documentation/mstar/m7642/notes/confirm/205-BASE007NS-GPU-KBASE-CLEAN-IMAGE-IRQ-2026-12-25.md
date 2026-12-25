# 205 · 干净 kbase 镜像 + 强制 clock toggle 仍无 reset IRQ

两个 workspace 已固定：

```text
base007ns         Panfrost=y
base007ns-kbase   Panfrost=n + PM_DEVFREQ/OPP
```

在干净的 `base007ns-kbase` 镜像上：

- 无 Panfrost 占用；
- vendor 原生 level-trigger；
- vendor 原生 reset mask；
- 额外强制 `clk_disable_unprepare()/clk_prepare_enable()` 以重放 MStar PM 序列。

结果仍：

```text
GPU identified as 0x2 arch 7.4.0 r1p0 status 0
Reset interrupt didn't reach CPU
Late backend initialization failed
probe failed with error -22
```

并且强制 toggle 产生 clk_unprepare warning，说明原 clock 状态是 unprepared/已关闭，
但 MStar PM 序列重放后 GPU IRQ 仍不到 CPU。

因此已排除：

- Panfrost 占用/遗留状态；
- GIC trigger level/edge；
- IRQ mask/disabled；
- clock/PM 序列未重放。

剩下就是 MStar GPU IRQ route 本身。

TV 已恢复正常 `base007ns`，Panfrost/DRM 正常。目标 active。
