# M7642 eMMC clock + FCIE reordered series (2026-12-22)

Branch: `fcie-upstream-v9`
Worktree: `/home/emfox/coding/m7642-build/kernel/fcie-upstream-v9`
Base: `1a4cb3e` (upstream-dts-v3, v7.4 final + four base DTS commits)

Order:

1-2  eMMC PLL: binding, driver (PLL reg range 0x200, pure clock)
3-5  CLKGEN0: binding, driver, clock-generator sources
6    irqchip: allow MST_IRQ on ARCH_MSTAR
7    FCIE binding (includes mstar,emmc-pll syscon phandle)
8    FCIE core driver
9    FCIE host: program ATOP/BYPASS PHY mode through PLL regmap
10-12 DTS: PLL node (reg 0x200), CLKGEN0 node, FCIE/board enable
13   MAINTAINERS: FCIE files

The CLKGEN0 source table uses one source/rate/fw_name table and cites the
vendor eMMC_linux.h BIT_FCIE_CLK_* definitions and
eMMC_platform.c:eMMC_clock_setting().

The PLL clock driver no longer writes ATOP/SDR registers.  The FCIE host
programs the common vendor clear sequence and the BYPASS state; the vendor
8-bit SDR macro path was tested on this board and caused the HS switch to
time out, so it is not enabled.

Not sent.  See `notes/pll-sdr-init-magic.md` for the magic-value audit.
