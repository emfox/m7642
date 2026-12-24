# M7642 eMMC final 7-patch series (2026-12-22)

技术细节（硬件流程、设计原因、已知坑）：[TECH.md](TECH.md)

Base: `1a4cb3e` (upstream-dts-v3)

Final folded series:

1. phy: add PHY_MODE_MMC for MMC timing selection
2. dt-bindings: clock: add the MStar M7642 eMMC PLL and CLKGEN0
3. clk: mstar: add the MStar M7642 eMMC PLL and CLKGEN0
4. irqchip: mstar: allow MST_IRQ on ARCH_MSTAR
5. dt-bindings: mmc: add the MStar M7642 FCIE controller
6. mmc: mstar-fcie: add the MStar M7642 FCIE eMMC host driver
7. arm64: dts: mstar: add M7642 eMMC clocks and FCIE

The PLL driver provides 1x/2x/300 kHz clocks and a generic PHY provider;
CLKGEN0 selects the eMMC clock; FCIE uses the PHY and supports SDR at
HS52.  Regulator lookup and SG block-size handling are included in the
FCIE driver patch.  pinctrl/chiptop and HS200/HS400 remain out of scope.
