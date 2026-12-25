# 215 · GIC target/enable/trigger 全部验证，GPU 未拉 IRQ

mainline GIC 实读：

```text
GICD_ISENABLER2 = 0x00200010   (hwirq85 enabled)
GICD_ICFGR3     = 0x55555555   (SPI48..63 level)
GICD_ITARGETSR  = 0x01010101   (SPI 53 target CPU0)
```

所以 GIC 的：

- enable
- level trigger
- CPU target

都正确；IRQ 仍然计数 0，说明 GPU 内部没有把 IRQ 输出拉高。

需要继续查：

- GPU 内部 IRQ mask / power-off 状态；
- MStar PM 中 GPU IRQ 输出使能位；
- 为什么 `SHADER_PWRACTIVE=0`（可能 GPU core 未真正 active）。

TV 已恢复正常 mainline，Panfrost/DRM 正常。目标 active。
