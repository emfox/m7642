# display-aosp patch stack

技术细节（硬件流程、设计原因、已知坑）：[TECH.md](TECH.md)

This directory is the optional `08-display-aosp` layer, based on the
cumulative `01`..`07` stack.  It contains Android TV / MI_OSD alignment patches
that are layered on top of the **base** MStar M7642 DRM/KMS driver.  The base driver is intended
for standard Linux userspace (Debian/Wayland); AOSP-specific GOP routing,
MI_OSD-style multi-GOP initialization and vendor-extra register programming are
kept out of it.

Kernel tree tags (in `m7642-build/kernel/display-phase1`):

- `display-base`: generic DRM/KMS hardware support
  (probe/modeset/plane/PRIME/PRIME-CMA/RGB565/YVYU/vblank/events/fbdev,
  render node, syncobj).
- `display-aosp-full`: base + Android TV/MI_OSD alignment.

Patch application (on top of the cumulative 01..07 stack):

```sh
cd m7642-build/kernel/display-phase1
# current tags: display-base = b93211bd11b5, display-aosp-full = f72aad79146a
git apply ../../patches/display-aosp/0001-drm-mstar-aosp-mi_osd-compat.patch
```

The patch currently adds:

- inactive GOP initialization (`mstar_gop_init_inactive`);
- vendor HAL_GOP_Init/MDrv_GOP_Init per-GOP extra writes for inactive GOPs;
- all-five-mux OSD enable path;
- Mode1 GOP0 enable bits (`0x1F26216C` bits 7:6);
- SetVOPNBL register writes;
- Android-normal GOP_INT bit0 clearing.

The AOSP patch does **not** implement GOP window alpha compositing: the
vendor GOP MIXER is a stub in this build (see `notes/confirm/37-*`).
