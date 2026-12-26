# Driver series (binding + driver, no DTS)

Each subsystem series contains its binding patch(es) first, then its driver
patch(es).  DTS is separate in `12-dts-incremental-v1`.  Apply
`emmc-fcie` before `display` because the display series updates the CLKGEN0
binding.

| series | contents |
|---|---|
| `emmc-fcie/` | PHY mode, eMMC PLL/CLKGEN0 binding+driver, MST_IRQ Kconfig, FCIE binding+driver |
| `input-ir/` | RCA IR binding+driver |
| `rtc/` | PM RTC binding+driver |
| `gpu/` | GPU clock binding, Mali binding, Panfrost/GPU driver |
| `display/` | GOP clock IDs binding, GOP display binding, CLKGEN0 gate driver, DRM/KMS driver |

Not included here:
- watchdog Kconfig already sent in v4;
- display `MAINTAINERS` entry from the old display series, because its
  `drivers/clk/mstar/` and `drivers/gpu/drm/mstar/` paths cover MStar drivers
  beyond M7642;
- local gflip/pnl/AOSP fallback.
