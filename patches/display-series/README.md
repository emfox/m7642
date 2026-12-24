# MStar M7642 display patch series

技术细节（硬件流程、设计原因、已知坑）：[TECH.md](TECH.md)

Clean display-line series extracted from the development history.  It applies to
the project's kernel baseline `base006-ns` (`0b6104d661ee`) and reproduces the
two saved display tags:

- after 0001-0004 = `display-base` (`b93211bd11b5`)
- after 0005    = `display-aosp-full` (`f72aad79146a`)

Apply in order:

```sh
cd m7642-build/kernel/display-phase1
git checkout base006-ns
while read -r p; do git apply ../../patches/display-series/"$p"; done \
  < ../../patches/display-series/series
```

Contents:

1. `0001-arm64-dts-m7642-display-memory-and-fbcon.patch`
   - reserve the GOP/boot-framebuffer memory windows in the M7642 DTS
   - enable the tty0 framebuffer console
2. `0002-video-fbdev-mstar-gflip-display-support.patch`
   - GOP/boot-framebuffer support updates in mstar-gflip
3. `0003-video-fbdev-mstar-pnl-display-support.patch`
   - panel init/register updates in mstar-pnl
4. `0004-drm-mstar-gop-kms-base.patch`
   - Kconfig/Makefile + the base `mstar_drm.c` driver:
     KMS/atomic, GEM-DMA/CMA primary, overlay, alpha/zpos/geometry,
     RGB565/YVYU, PRIME, vblank/page-flip/out-fence, syncobj, render node, fbdev
5. `0005-drm-mstar-aosp-mi_osd-alignment.patch`
   - optional Android TV / MI_OSD alignment layer
     (inactive GOP init, vendor-extra writes, 5-mux OSD, Mode1, VOPNBL,
     GOP_INT Android-normal bit0)

The Debian/Wayland path uses only 0001-0004; AOSP/TV builds add 0005.

Verification (2026-12-24):

- applied 0001-0004 on a clean `base006-ns` worktree:
  resulting DTS/DRM/fbdev files are byte-identical to `display-base`
- applied 0005:
  resulting `mstar_drm.c` is byte-identical to `display-aosp-full`

Evidence for the display work:

- `Documentation/mstar/m7642/notes/confirm/46-MSTAR-DRM-BASE-VS-AOSP-LAYERING-2026-12-24.md`
- `.../49-MSTAR-DEBIAN-WAYLAND-WESTON-2026-12-24.md`
- `.../50-MSTAR-DEBIAN-FLEX-LAUNCHER-2026-12-24.md`
- `.../52-MSTAR-AOSP-PATCH-STACK-VERIFY-2026-12-24.md`
