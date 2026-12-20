# CLKGEN0 clock controller — v1 prepared 2026-12-21, not sent

Base: `1e61db4fe7c3` (v7.4-rc7).
Branch in `kernel/linux-up-clk`: `upstream-clkgen0-v1` @ `d29252afd3d0`.
Two patches:
`0001` binding (adds the dt-bindings header and MAINTAINERS entry) and
`0002` driver.

## What it does

CLKGEN0 owns the eMMC controller clock's source mux and gate.  The node is a
single clock-controller at `0x1f201600` (0x200 bytes), not one node per mux.

The register at CLKGEN0 index 0x64 (byte offset 0x190):

- bits 5:2: source mux; `0x0` is the 12 MHz crystal, `0xb` the eMMC PLL 1x
  output and `0xc` the eMMC PLL 2x output;
- bit 0: gate, active high disable;
- bit 6: written by the vendor source-change sequence (clear, wait a
  reference cycle, change the source, set again); the driver mirrors it;
- bit 1 (invert) and bit 7 are left alone.

The output ID `MSTAR_M7642_CLKGEN0_FCIE` is in
`include/dt-bindings/clock/mstar-m7642-clkgen0.h`.

## What is not modelled yet

The mux has further inputs from the clock generator (12M/20M/32M/36M/40M/
43.2M/54M/62M/72M/86M/24M/48M, 300 kHz) and `0xa` (the vendor name table
calls it `g_nfie_clk_emmcpll`; possibly the PLL base/4x tap).  Those clock providers do not exist
in the tree, so the binding only lists `xtal`, `emmc_pll_1x` and
`emmc_pll_2x`.  An unsupported source left by the bootloader makes
`get_parent()` warn and fall back to the crystal index.  The 300 kHz
identification clock is therefore not available yet; the eMMC controller
driver is not upstream either.

## Dependencies

The parent clocks come from the separate eMMC PLL series
([../upstream-clk-v2/](../upstream-clk-v2/README.md)).  `ARCH_MSTAR` is added
by the arm64 M7642 SoC series, which is also prepared but not sent; until
then the driver builds only with `COMPILE_TEST`.

## Validation

- `make ARCH=arm64 dt_binding_check DT_SCHEMA_FILES=Documentation/devicetree/bindings/clock/mstar,m7642-clkgen0.yaml` passes (`yamllint` skipped by the script here).
- `clk-m7642-clkgen0.o` builds as a module on x86_64 with `COMMON_CLK=y` and
  `COMPILE_TEST=y`, `W=1` clean.
- **Not tested on hardware**; there is no upstream eMMC controller consumer
  to test it against yet.

No mail has been sent.
