# arm64 DTS v5 — 2026-12-26

Base: Linux v7.4 final; based on `09-dts-v4` except the display-memory commit
is replaced by the GOP display controller and timing nodes.

v5 changes relative to v4:

- drop the display memory reservation and simple-framebuffer nodes;
- add the `mstar,m7642-gop` binding and board node with GOP/OSD/STGEN
  register windows and 1920x1080 `display-timings`;
- update MAINTAINERS for the display binding and drm/mstar driver.

Validation:

```text
DTB build: PASS (mstar/m7642-ffalcon-65s535d-pro.dtb)
dt-doc-validate: GOP binding PASS
dt-validate: no display/GOP/timing errors
```

The display drivers are in `10-display-drm-kms`; local gflip/pnl patches are
not part of the upstream DTS series.  The series was prepared with AI
assistance; the human submitter must add Signed-off-by.
