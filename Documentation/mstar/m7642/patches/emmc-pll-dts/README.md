# eMMC PLL DTS — draft (2026-12-21), not part of a series yet

Adds the `emmc_pll` node to `m7642.dtsi` with the model decided in
[notes/emmc-pll-dts-model.md](../../notes/emmc-pll-dts-model.md):

- the PLL is its own clock provider with one register range, two outputs
  (`#clock-cells = <1>`: 1x and 2x);
- CLKGEN0's source mux and gate are not part of it; they belong to the M7642
  CLKGEN0 clock controller, which is a separate provider.

Patch is against `upstream-dts-v3` (`c619556`), worktree branch
`emmc-pll-dts-wip` @ `48d02358bb75`.

Validation: the board DTS compiles with cpp + dtc (no schema check yet — the
`mstar,m7642-emmc-pll` binding v2 must be in the tree first, and it drops the
second reg range).

This node has no consumer in the DTS yet: the FCIE controller node comes with
its driver, and it will reference the CLKGEN0 clock, not this PLL directly.
