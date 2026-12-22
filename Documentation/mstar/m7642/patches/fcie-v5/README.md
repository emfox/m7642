# M7642 eMMC final 7-patch series (2026-12-22)

Branch: `fcie-upstream-v14`
Worktree: `/home/emfox/coding/m7642-build/kernel/fcie-upstream-v14`
Base: `1a4cb3e` (upstream-dts-v3)

This is the folded submission series.  The 17-patch staging tree is in
`../fcie-v4/`; the original 13-patch reordered tree is in `../fcie-v3/`.

Order:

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
