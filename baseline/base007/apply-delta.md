# base007 relative to base006

Created 2026-12-24 from `baseline/base006`:

- kernel patches replaced by all 19 patches from `baseline/base007-ns`
  (including display/DTS/FCIE split);
- kernel config based on `base006` config, with:
  - `# CONFIG_MMC_MSTAR_MCI is not set`
  - `CONFIG_MMC_MSTAR_FCIE=y` (built-in FCIE, not module)
  - FCIE dependencies: `CONFIG_MSTAR_M7642_EMMC_PLL=y`,
    `CONFIG_MSTAR_M7642_CLKGEN0=y`, `CONFIG_MST_IRQ=y`;
- DTS archive replaced by `base007-ns` DTS (M7642 + FFALCON 65S535D Pro);
- Debian `initramfs/` and `rootfs-overlay/` kept from base006.
