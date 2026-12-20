# eMMC PLL v2 — prepared 2026-12-21, not sent

Base: `1e61db4fe7c3` (v7.4-rc7).
Previous thread: <https://lore.kernel.org/all/20261210082710.7-1-emfox@debian.org/>

The two patches are in this directory (`0000` cover, `0001` binding, `0002`
driver).  The branch in `kernel/linux-up-clk` is `upstream-clk-v2`
(`62441a8db26b`); the old v1 commit is kept as branch `upstream-clk-v1`.

## What changed from v1

Addresses Conor's and Daniel's structural comments and the Sashiko items;
the `ARCH_MSTAR` availability is an ordering dependency (see below):

- **gate/mux split**: the PLL is now a clock provider of its own with one
  register range.  The source mux and the gate in CLKGEN0 are separate clocks
  for the M7642 CLKGEN0 clock controller; the PLL binding does not reference
  CLKGEN0 at all.  The driver loses its gate `ioremap`, enable/disable and
  is_enabled ops.  `#clock-cells` is now `<1>`: the PLL exposes its 1x table
  clock and a 2x output (a fixed factor of the 1x rate); the IDs are in
  `include/dt-bindings/clock/mstar-m7642-emmc-pll.h`.
- **binding**: dropped the second `reg`, `reg-names`, `clock-names` and the
  driver-policy sentence; dropped the fixed-clock provider from the example;
  the example node is now `clock-controller@1f247e00`.
- **driver**: `recalc_rate()` returns 0 for rows the table does not describe;
  reset/DDFSET/feedback-divider writes use read-modify-write; the reset pulse
  and the final write are read back before their delays; the redundant
  `devm_kstrdup()` is gone; Kconfig is `tristate`; the
  `CLK_SET_RATE_GATE` comments now describe prepare/unprepare, not
  enable/disable.
- **CLK_SET_RATE_GATE and the bootloader-enabled PLL**: the gate is no longer
  owned by this driver, so it cannot gate it.  The property protects the
  prepared state; switching the eMMC mux away from the PLL before a rate
  change is the CLKGEN0 clock controller's job.  The cover letter says so.

The 4x tap and the power bit, followed up after v2:

- the vendor `gu8clkeMMCtable` has 16 names; index 10 (`0xa`) is
  `g_nfie_clk_emmcpll`, while the vendor header defines `0xb`/`0xc` as the 1x/2x
  PLL outputs.  The `0xa` source's rate/role is not confirmed; it may be the
  PLL base/4x tap.  `CLK_SRC_EMMC_PLL_4X_CLK` is defined but unused.  This
  series only exposes the confirmed 1x/2x outputs; `0xa`/4x remain unmodelled
  pending hardware confirmation.
- the PLL block has no power/enable bit: the vendor PLL sequence only writes
  reset, DDFSET, feedback divider, post divider and test.  The gate in
  CLKGEN0 is the enable on this path (owned by the CLKGEN0 clock controller);
  `reg_emmcpll_0x68` bit0/1 (`reg_emmc_en`/`reg_emmc_ddr_en`) are pad/PHY
  settings written by `eMMC_pads_switch()`, not a PLL clock gate.

Evidence is in [notes/emmc-pll-dts-model.md](../../notes/emmc-pll-dts-model.md).

A static check of the PLL table (see
[notes/clkgen-registers.md](../../notes/clkgen-registers.md) section 5): all
rows but the 200 MHz one satisfy `rate * (hi + lo/65536) = 6912 >> k` for
pdiv 1/2/4/7; the 200 MHz row gives 7203, i.e. about 191.9 MHz.  The vendor
comment next to the active row says 195 MHz and its commented-out alternative
would give 200 MHz.  The driver still reports 200000000 for that row; this
is a static finding and needs a hardware frequency measurement before it is
changed.

## Validation

- `make ARCH=arm64 dt_binding_check
  DT_SCHEMA_FILES=Documentation/devicetree/bindings/clock/mstar,m7642-emmc-pll.yaml`
  passes (`yamllint` was skipped by the check script in this environment).
- `clk-m7642-emmc-pll.o` builds as a module on x86_64 with `COMMON_CLK=y` and
  `COMPILE_TEST=y`, with `W=1` clean.
- `checkpatch.pl --strict`: 0 errors / 0 warnings on the binding; the driver
  only gets the generic new-file MAINTAINERS warning (the file is under the
  existing `drivers/clk/mstar/` entry).
- **Not tested on hardware.**  The 200 MHz row was read back with the v1
  driver; the v2 register handling changes are compile-tested only.  The cover
  letter says this.

## Dependencies / ordering

`ARCH_MSTAR` is added by the arm64 M7642 DTS v3 series, which is prepared but
not sent either.  Until that series is merged this driver is only buildable
with `COMPILE_TEST`.  The DTS node draft in `patches/emmc-clock-dts/` was updated
for the v2 binding (no `clock-names`, `#clock-cells = <1>`), but it cannot be
validated against the in-tree schemas until this binding is applied.

No mail has been sent.
