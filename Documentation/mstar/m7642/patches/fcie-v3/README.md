# M7642 eMMC clock + FCIE reordered series (2026-12-22)

Branch: `fcie-upstream-v11`
Worktree: `/home/emfox/coding/m7642-build/kernel/fcie-upstream-v11`
Base: `1a4cb3e` (upstream-dts-v3, v7.4 final + four base DTS commits)

Order:

1-2  eMMC PLL: binding, driver (PLL reg range 0x200, clock + generic PHY)
3-5  CLKGEN0: binding, driver, clock-generator sources
6    irqchip: allow MST_IRQ on ARCH_MSTAR
7    FCIE binding (phys/phy-names for the eMMC PHY)
8    FCIE core driver
9    FCIE host: use the eMMC PHY provider
10-12 DTS: PLL node (reg 0x200, #phy-cells), CLKGEN0 node, FCIE/board enable
13   MAINTAINERS: FCIE files

Phase-1 PHY architecture:

- PLL node exposes `#clock-cells` and `#phy-cells`;
- PLL driver registers a generic PHY provider and owns the ATOP/pad controls;
- FCIE binding uses standard `phys = <&emmc_pll>` / `phy-names = "emmc"`;
- FCIE no longer accesses the PLL/ATOP regmap;
- CLKGEN0 still uses `mstar,emmc-pll` for the 300 kHz test-clock bit.

The CLKGEN0 source table uses one source/rate/fw_name table and cites the
vendor eMMC_linux.h BIT_FCIE_CLK_* definitions and
eMMC_platform.c:eMMC_clock_setting().

The validated FCIE path keeps BYPASS for legacy and HS52; the vendor 8-bit
SDR macro path caused the HS switch to time out in board testing and is not
enabled.

Not sent.  See `notes/pll-sdr-init-magic.md` for the magic-value audit.
