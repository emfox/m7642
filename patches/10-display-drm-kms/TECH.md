# 10-display-drm-kms 技术说明

- Driver: `drivers/gpu/drm/mstar/mstar_drm.c` (moved from drm/sysfb).
- Binding: `mstar,m7642-gop` with three exclusive `reg` windows:
  GOP banks `0x1f240000+0x3000`, OSD mixer `0x1f260000+0x1000`, and
  STGEN/scaler `0x1f262000+0x1000` (`reg-names = "gop", "osd", "stgen"`).
  `display-timings` is the fixed mode.
- The driver maps the three windows with
  `devm_platform_ioremap_resource_byname()`, takes the mode from
  `display-timings`, uses standard GEM DMA primary/overlay planes, and exposes
  fbdev through DRM fbdev emulation.  It does not map the whole RIU.
- GOP clock gates are in CLKGEN0 (`0x1f201700/704`), not part of the GOP
  windows.  The CLKGEN0 provider now exposes GOP0/GOP1/GOP2 gates and the
  DRM driver enables them with `devm_clk_get_enabled()`.  The gate source
  mux bits `[4:2]` are left at the bootloader-selected source; the gate is
  modeled, not a full GOP clock mux/rate tree.
- `DRM_MSTAR` selects `VIDEOMODE_HELPERS` for `of_get_drm_display_mode`.
- Hardware validation: disp7 (gflip disabled), kernel #2, GOP0/2 GWIN,
  scaler 1920x1080 -> 3840x2160, fb0 mstar-drmdrmfb, connector
  connected/enabled, no display errors.  `/proc/iomem` shows the three GOP
  windows disjoint from UART/CLKGEN0 children.
- Local-only pieces: mstar-gflip fbdev, mstar-pnl timing replay,
  Android MI_OSD.  They are not loaded/needed by the tested DRM path.
