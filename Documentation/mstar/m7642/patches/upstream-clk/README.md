# eMMC PLL v2 — not started (status 2026-12-21)

The v1 review is in the v1 thread:
<https://lore.kernel.org/all/20261210082710.7-1-emfox@debian.org/>

Open design points that block a simple v2:

- Conor: the 4-byte CLKGEN0 gate carved into `reg` overlaps a future CLKGEN0
  node; it should be a syscon reference, and the PLL and the gate may actually
  be **two clocks**.
- Daniel: the clock tree is typically power bit -> gate -> main-PLL output mux
  -> clock; see his WIP sigmastar tree, which has `clk-msc313-clkgen.c` and a
  gate driver for the clock generator.
- Our own bring-up tree already shows the source mux/gate lives in the same
  CLKGEN0 word (`MSTAR_M7642_CLKGEN0_PA`): bit 6 selects the PLL, bits 5:2 are
  the divider mask, bit 0 is the gate.

Therefore the next version needs a real clock-controller model for CLKGEN0
(or at least a syscon plus a deliberate decision on the two-clock question),
not a mechanical fix of the six Sashiko findings.  The DTS v3 series drops the
`emmc_pll` node until this is settled.

Other v1 findings still to apply in v2:

- `recalc_rate()` should return 0 when the row is unknown;
- `set_rate()` must gate a bootloader-enabled PLL, and use read-modify-write
  for the reset/DDFSET/FBDIV registers; flush/read back before the settle wait;
- Kconfig should be tristate and the `ARCH_MSTAR` dependency must wait until
  arm64 M7642 platform support is in;
- drop the redundant `devm_kstrdup(dev_name())`;
- binding: drop OS/driver policy wording, drop the unrelated fixed-clock from
  the example, use a generic node name, and remove the gate range.

No v2 patches have been generated yet.
