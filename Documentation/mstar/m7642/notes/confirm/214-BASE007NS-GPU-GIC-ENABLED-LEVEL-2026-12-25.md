# 214 · GIC hwirq85 已 enabled/level，GPU 侧未拉 IRQ

mainline GIC distributor 实读：

```text
GICD_ISENABLER2 = 0x00200010  (bit21 = hwirq85 enabled)
GICD_ICFGR3     = 0x55555555  (SPI 48..63 全部 level)
```

所以 GPU IRQ route 和 trigger 在 GIC 侧都是正常的。

mainline 与 Android 的 11 个 PM 寄存器差异：

```text
mainline -> Android
0x221030 0x0 -> 0x7
0x221130 0x116B -> 0xB4B5
0x221134 0x2C5 -> 0x1228
0x2211AC 0xAFE1 -> 0x2FC0
0x2211B0 0x34 -> 0x37
0x2211B4 0x4FBB -> 0x4FAB
0x2211BC 0x18A0 -> 0x80
0x2211C4 0x10 -> 0x5810
0x2211CC 0x0 -> 0x160
0x2211DC 0xA00 -> 0xFFFF
0x2211E0 0xA00 -> 0xFFFF
```

在 exact platform/init 基础上重新加入这 11 个 Android 状态值后，kbase reset
IRQ 仍失败：

```text
Reset interrupt didn't reach CPU
Late backend initialization failed
```

因此：

- GIC 85 已 enabled + level；
- PM 11 状态值不是 IRQ 缺失根因；
- 是 GPU 侧没有把中断输出拉高，需继续查 GPU 内部/MStar PM 的 IRQ 使能。

TV 已恢复正常 mainline，Panfrost/DRM 正常，IRQ 计数仍为 0。目标 active。
