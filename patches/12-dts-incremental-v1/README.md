# DTS incremental v1

Base: sent `09-dts-v4` (v4 final), Linux 7.4.

This is a DTS-only incremental series. It does not contain driver bindings.

Patch:

```text
0001 arm64: dts: mstar: add M7642 peripheral and display nodes
```

Adds the eMMC/FCIE, IR, RTC, GPU and display nodes on top of v4.  The
corresponding bindings and drivers are in `13-drivers/*` and must be
applied first; this DTS series does not compile standalone without those
bindings/headers.  Apply `13-drivers/emmc-fcie` before
`13-drivers/display` because the display series updates the CLKGEN0 binding.

Not included:
- watchdog node is already in v4;
- watchdog Kconfig is already in v4;
- local gflip/pnl/AOSP fallback is not part of the upstream series.
