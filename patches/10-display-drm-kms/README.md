# 10-display-drm-kms

Base: Linux 7.4 + earlier M7642 series (display branch based on 690d917ef0db).

Patches (driver-only, 2):

```text
0001 clk: mstar: add the M7642 GOP clock gates
0002 drm/mstar: add the M7642 GOP KMS driver
```

The bindings and DTS are in `09-dts-v5`; do not send duplicate copies in this
series.  The GOP0/GOP1/GOP2 gates are exposed by the CLKGEN0 provider as
root/unparented gate clocks because the GOP source mux is firmware-selected
and is not modeled.  The DRM driver enables the gates through CCF and never
changes the source mux.  gflip, pnl timing replay and Android MI_OSD remain
local fallback patches and are not part of this series.

Validation: `mstar-drm` probes GOP0, connector connected/enabled 1920x1080,
fb0 `mstar-drmdrmfb`; source runs on disp8 (md5
`b712ea3cfe494032e4b52af691967ed9`).  `disp8` is the root/unparented gate
build; `disp7` was the previous gate-parent build.

The series was prepared with AI assistance.  The human submitter must add
Signed-off-by; checkpatch currently reports missing Signed-off-by and
per-patch MAINTAINERS hints.
