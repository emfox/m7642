# M7642 eMMC PLL / CLKGEN0 DTS 草稿技术说明

本目录是 2026-12-21 的 **DTS 草稿**，不是完整驱动系列；它用于把 eMMC clock
在设备树里的模型定下来。当前最新完整实现和验证以 `patches/fcie/` +
`baseline/base006-ns` 为准。

## 1. 模型结论：两个 provider，不用 syscon

- `emmc_pll: clock-controller@1f247e00`
  - 只描述 PLL 自己的寄存器；
  - `clocks = <&xtal>`；
  - `#clock-cells = <1>`：输出 1x、2x（以及 300 kHz test clock 在驱动中作为
    独立输出建模）；
  - 不再引用 CLKGEN0。
- `clkgen0: clock-controller@1f201600`
  - `reg = <0 0x1f201600 0x200>`；
  - parent：`xtal`、`emmc_pll_1x`、`emmc_pll_2x`；
  - `#clock-cells = <1>`，当前输出 `MSTAR_M7642_CLKGEN0_FCIE`。
- 原因：PLL 负责 PLL 段，source mux 和 gate 在 CLKGEN0；把它们拆成两个时钟
  provider 后，不再需要从别的 block 里 carve 4 个字节做 syscon，PLL 驱动也
  不需要操作别人的 clock controller。

## 2. 时钟寄存器语义

`CLKGEN0 index 0x64` = `0x1f201790`：

| bits | 含义 | 关键点 |
|---|---|---|
| 0 | gate | 1 = 关；不能按常见 enable=1 写 |
| 5:2 | 源选择 | 0xB=PLL 1x，0xC=PLL 2x，0xD=300 kHz |
| 6 | glitch-free/最终 source select | 先清后置，不是 gate |
| 7 | 保留 | 保持原值 |

切换序列：清 bit6 → 等约 7 us → 写 bits5:2 → 置 bit6；bit7 保留。
PLL 没有独立 power/enable 位；ATOP/SDR 属于 PHY，不属于 PLL clock provider。
300 kHz 来自 PLL test register，不是一个独立 PLL 输出频率表行。

## 3. 为什么只是草稿

- 目前只有时钟 provider 节点，没有 FCIE consumer；FCIE controller 节点和
  驱动由 `patches/fcie/` 系列添加。
- 草稿节点的 PLL `reg` 是 `0x100`，但完整 PHY/ATOP 编程会访问到 `0x1fc`，
  所以完整实现必须使用 `0x200` 范围；使用草稿时不要直接当作最终 binding。
- 该模型对应的 binding/driver 在 `patches/fcie/` 已完整实现；草稿保留用于
  记录设计取舍和早期 DTS 关系，不是当前独立可应用系列。
- 不要把这些 DTS 节点与旧 mstar-mci bring-up DTS 混用；它基于 DTS v3 的
  M7642 SoC 节点。

## 4. 已知待定问题

- CLKGEN0 的其他源（clock_gen 的 12/20/32/.../300k 档）还缺 parent provider，
  当前只建模 xtal、PLL 1x/2x；
- CLKGEN2 的 `reg_ckg_fcie_syn`（0x1f201430，bit0/1 必须为 01）属于哪条 clock
  还未建模；
- PLL 4x 是否存在/如何选择未闭合；当前只用 1x/2x；
- 1.8V/ATOP、BYPASS、SDR macro 应放在 PHY/MMC 序列，不能在 PLL clock
  provider probe 里当成 clock 初始化副作用。

## 5. 文件

- `0001-arm64-dts-mstar-add-the-M7642-eMMC-PLL.patch`
- `0002-arm64-dts-mstar-add-the-M7642-CLKGEN0-clock-controll.patch`
