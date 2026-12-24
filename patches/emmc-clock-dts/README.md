# eMMC clock DTS — draft (2026-12-21), not part of a series yet

技术细节（硬件流程、设计原因、已知坑）：[TECH.md](TECH.md)

Adds the `emmc_pll` and `clkgen0` nodes to `m7642.dtsi` with the model decided
in [notes/emmc-pll-dts-model.md](../../notes/emmc-pll-dts-model.md):

- the PLL is its own clock provider with one register range and two outputs
  (`#clock-cells = <1>`: 1x and 2x);
- CLKGEN0's source mux and gate belong to the M7642 CLKGEN0 clock controller,
  a separate provider (`#clock-cells = <1>`, currently one output: FCIE);
- the crystal and the two PLL outputs are the only parents described; the
  clock generator's other mux inputs do not have a provider yet.

Two patches, against `upstream-dts-v3` (`c619556`), worktree branch
`emmc-clk-dts-wip` @ `f44f859b9d68`:

- `0001`: the `emmc_pll` node;
- `0002`: the `clkgen0` node and the PLL output ID header include.

Validation: the board DTS compiles with cpp + dtc after picking up the PLL
output header from the clock series.  Schema validation still needs the
`mstar,m7642-emmc-pll` and `mstar,m7642-clkgen0` bindings in the tree.

Neither node has a consumer in the DTS yet: the FCIE controller node comes
with its driver and will reference the CLKGEN0 clock.
