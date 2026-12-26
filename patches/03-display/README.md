# 03-display

Base: after `02-fcie` (Linux 7.4 + `01-dts` + `02-fcie`).

Patches:

```text
0001 arm64: dts: mstar: add display memory and framebuffer console for FFALCON 65S535D Pro
0002 video: fbdev: mstar-gflip: add display support (complete driver)
0003 video: fbdev: mstar-pnl: add display support (complete driver)
0004 drm: mstar: add GOP KMS base driver
```

This is the base display stack (DTS display memory/fbcon, legacy fbdev
drivers, and DRM/KMS).  The optional AOSP/MI_OSD alignment is layered later
as `08-display-aosp`.


> **2026-12-26 update:** The upstream display replacement is now
> `10-display-drm-kms` + `09-dts-v5`.  `0001` (display memory/simplefb) and
> `0004` (old sysfb GOP base driver) are superseded for the new path.
> `0002` (mstar-gflip) and `0003` (mstar-pnl timing replay) are kept only as
> local fallback patches.
