# eMMC PLL v1 — superseded by v2 (status 2026-12-21)

> **v1 patches (2)** are kept here as the sent v1 history.  The old split v2/
> clkgen0 series has been removed (superseded by the integrated 13patch); the
> latest clock implementation is the 6 clock commits in `base006-ns`.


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
  CLKGEN0 word (`MSTAR_M7642_CLKGEN0_PA`): bit 0 is the gate (1 = off),
  bits 5:2 are a 4-bit source mux (0xb PLL 1x, 0xc PLL 2x, 0xd 300 kHz),
  bit 6 is set by the vendor on every source switch, in both the PLL and the
  clock_gen path (the old note that it "selects the PLL" was too strong).

Therefore the next version needs a real clock-controller model for CLKGEN0
(or at least a syscon plus a deliberate decision on the two-clock question),
not a mechanical fix of the six Sashiko findings.  The DTS v3 series drops the
`emmc_pll` node until this is settled.

Model decision (2026-12-21): the PLL is a clock provider of its own
(one reg range, no CLKGEN0 reference); the source mux and gate are a separate
clock in the CLKGEN0 clock controller.  DTS draft:
`patches/emmc-clock-dts/0001-arm64-dts-mstar-add-the-M7642-eMMC-PLL.patch`.
Details and the vendor register evidence:
[notes/emmc-pll-dts-model.md](../../notes/emmc-pll-dts-model.md).

Other v1 findings still to apply in v2:

- `recalc_rate()` should return 0 when the row is unknown;
- `set_rate()` must gate a bootloader-enabled PLL, and use read-modify-write
  for the reset/DDFSET/FBDIV registers; flush/read back before the settle wait;
- Kconfig should be tristate and the `ARCH_MSTAR` dependency must wait until
  arm64 M7642 platform support is in;
- drop the redundant `devm_kstrdup(dev_name())`;
- binding: drop OS/driver policy wording, drop the unrelated fixed-clock from
  the example, use a generic node name, and remove the gate range.

With the model above, v2 also drops the CLKGEN0 gate from binding and driver
entirely (second reg, reg-names, enable/disable/is_enabled); `#clock-cells`
stays `<0>` for now.  The PLL node name becomes `clock-controller@1f247e00`.

The old split v2 has been removed; latest clock work is in the integrated 13patch / base006-ns commits.
