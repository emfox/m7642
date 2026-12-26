# arm64 DTS v5 — 2026-12-26

Base: Linux v7.4 final; based on `09-dts-v4` except the display-memory commit
is replaced by the GOP display controller and timing nodes.

v5 changes relative to v4:

- add GOP0/GOP1/GOP2 clock IDs to the CLKGEN0 binding/header;
- drop the display memory reservation and simple-framebuffer nodes;
- add the `mstar,m7642-gop` binding and board node with GOP/OSD/STGEN
  register windows, GOP clock gates and 1920x1080 `display-timings`;
- update MAINTAINERS for the bindings, DTS and MStar driver paths.

The GOP0/GOP1/GOP2 clock gates are gate outputs of CLKGEN0.  The GOP source
mux is firmware-selected and is not modeled; the DTS does not encode ODCLK
or IDCLK parent clocks or rates.

Validation:

```text
DTB build: PASS (mstar/m7642-ffalcon-65s535d-pro.dtb)
dt-doc-validate: CLKGEN0/GOP bindings PASS
dt-validate: no display/GOP/timing errors
```

The display drivers are in `10-display-drm-kms`; local gflip/pnl patches are
not part of the upstream DTS series.  The series was prepared with AI
assistance; the human submitter must add Signed-off-by.
