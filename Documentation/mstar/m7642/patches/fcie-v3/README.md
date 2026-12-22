# M7642 eMMC clock + FCIE reordered series (2026-12-22)

Branch: `fcie-upstream-v8`
Worktree: `/home/emfox/coding/m7642-build/kernel/fcie-reordered-v8`
Base: `1a4cb3e` (upstream-dts-v3, v7.4 final + four base DTS commits)

This is the logically reordered form of the integrated 13-patch FCIE work:

1-3  eMMC PLL: binding, driver, SDR PHY state initialization
4-6  CLKGEN0: binding, driver, clock-generator sources
7    irqchip: allow MST_IRQ on ARCH_MSTAR
8-9  FCIE: binding, driver
10-12 DTS: PLL node, CLKGEN0 node, FCIE/board enable
13   MAINTAINERS: FCIE files

The ordering puts all bindings/drivers before the DTS additions and puts the
MST_IRQ Kconfig update before the FCIE binding/driver.  DTS now preserves the
v3 base's direct `mstar,msc313e-wdt` watchdog and v7.4 timer (no fixed
clock-frequency).

Not sent.  See `notes/pll-sdr-init-magic.md` for the SDR/ATOP value audit;
the current SDR PHY commit needs upstream rework before it should be sent as
a clock patch.
