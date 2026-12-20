# arm64 DTS v3 — prepared 2026-12-21, not sent

Base: `1e61db4fe7c3` (v7.4-rc7).
Previous thread: <https://lore.kernel.org/all/20261210125000.7-1-emfox@debian.org/>

Fixes the Sashiko v2 items:

- removed the `clocks` property from the ARMv8 timer (the binding forbids it);
- renamed the fixed-clock node from `oscillator` to `clock-12m`;
- the eMMC PLL node is **removed from this series**.  Its binding is being
  reworked (the gate is in CLKGEN0, not in the PLL block, and Conor asked for
  it to be a syscon/two-clock model).  It will return with that binding;
- the watchdog node now uses `mstar,msc313e-wdt` as fallback, matching the
  separately prepared watchdog binding v3;
- the first two patches keep Conor's Acked-by.

Validation: built `m7642-ffalcon-65s535d-pro.dtb` with `ARCH_MSTAR=y` and ran
`dt-validate` with the watchdog binding v3 applied.  One warning remains:

    serial@1f201300 (ns16550a): reg-shift: 3 is not one of [0, 1, 2]
    from schema $id: http://devicetree.org/schemas/reg.yaml

The existing 32-bit `arch/arm/boot/dts/sigmastar/mstar-v7.dtsi` has the same
`reg-shift = <3>`.  Fixing this needs a dtschema/generic `reg-shift` decision
or a specific UART compatible/quirk; it is not part of this series.

Dependency: the watchdog binding v3 must be applied before this series can
pass dtbs_check.  Not sent.
