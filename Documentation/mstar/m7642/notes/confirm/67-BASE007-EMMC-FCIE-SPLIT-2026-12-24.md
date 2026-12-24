# 67 · 2026-12-24 base007 eMMC 第 5/6 号按 FCIE 系列 + MCI 重做

原 base007-ns 的 commit 5（clk 混合）和 commit 6（FCIE+legacy MCI 混合）
已重做为：

```text
5  phy: add PHY_MODE_MMC for MMC timing selection
6  dt-bindings: clock: add the MStar M7642 eMMC PLL and CLKGEN0
7  clk: mstar: add the MStar M7642 eMMC PLL and CLKGEN0
8  irqchip: mstar: allow MST_IRQ on ARCH_MSTAR
9  dt-bindings: mmc: add the MStar M7642 FCIE controller
10 mmc: mstar-fcie: add the MStar M7642 FCIE eMMC host driver
11 mmc: mstar-mci: add legacy vendor MCI bring-up driver and M7642 core quirks
```

前 6 个对应 `patches/fcie` 0001-0006 的干净拆分；FCIE DTS 已在前面的
“新增 dts” commit（0002）中。AMD legacy MCI 驱动和 MMC core quirks 独立
为一个本地 commit，不再混进 FCIE 系列。

最终树保持不变：

```text
4dfe66b7dd7645b40b9403cc98a22c10b06214d2
```

`base007-ns` 现在为 21 个 commit；TV 未操作，`tv-quiz` 暂停，Android 在线。
