# base007-ns

`base007-ns` = `base006-ns-reorg` (9 feature-squashed commits from v7.4)
+ display-base 4 patches.

- 9 reorg commits: platform/boot+DTS, clocks, eMMC/FCIE, EMAC, USB/PHY,
  WiFi/mt76, partition parser, legacy fbdev, debug instrumentation.
- 4 display commits: DTS display/fbcon, mstar-gflip, mstar-pnl, DRM_MSTAR.
- Tree matches `display-base` tag `b93211bd11b5` exactly.
- Config = base006-ns config + the no-input display configuration used for
  the display-base/Flex Launcher test image `51d180d7...`.
- Initramfs = base006-ns initramfs + display-base test init.c/init (auto
  mstar-gflip fallback + fbcon banner).
- Local build only; TV was in use and not touched.
