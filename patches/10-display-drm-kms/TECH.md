# 10-display-drm-kms 技术说明

- Driver: `drivers/gpu/drm/mstar/mstar_drm.c` (moved from drm/sysfb).
- Binding: `mstar,m7642-gop`, `reg` is the RIU/display register window,
  `display-timings` is the fixed mode.
- The driver takes the mode from `display-timings`, maps `reg` with
  `devm_ioremap` (shared RIU; local mstar-gflip may still exist), uses a
  standard GEM DMA primary plane and overlay plane, and exposes fbdev through
  DRM fbdev emulation.
- `DRM_MSTAR` selects `VIDEOMODE_HELPERS` for `of_get_drm_display_mode`.
- Hardware validation: disp4, kernel #2, GOP0/2 GWIN, scaler 1920x1080 ->
  3840x2160, fb0 mstar-drmdrmfb, connector connected/enabled, no display
  errors.
- Local-only pieces: mstar-gflip fbdev, mstar-pnl timing replay,
  Android MI_OSD.  They are not loaded/needed by the tested DRM path.
