# 237 · 公开 MStar 中断控制器资料检索

检索到的公开源码/补丁是 ARMv7 MStar/SigmaStar 的：

```text
MST_IRQ / MSC313_PM_INTC
GIC SPI 2 作为父中断
PM intc 位于 PM_SLEEP 区域（例如 0x1c10）
```

这些不是 M7642/MT9652 的 GPU IRQ route 资料；没有找到：

- `0x1f20104c` 或 0x201000 窗口的公开寄存器定义；
- M7642 GPU 到 GIC 的 route/mux 源码；
- vendor `mstar_pm`/board IRQ 初始化的公开实现。

因此当前阻塞仍是 MStar GPU IRQ route/mux 未定位：vendor 和 mainline 的 GIC
hwirq85 都 enabled/level/target 正确，但 GPU reset 完成时 mainline 的 GIC
pending 始终为 0；0x1f20104c bit12 已证明不可写且无效。

TV 当前 normal mainline，Android full-cap su 保留。目标 blocked/paused。
