# 10-display-drm-kms

Base: Linux 7.4 + earlier M7642 series (display branch based on 690d917ef0db).

Patches:

```text
0001 dt-bindings: clock: add the MStar M7642 GOP clock gates
0002 clk: mstar: add the M7642 GOP clock gates
0003 dt-bindings: display: add the MStar M7642 GOP display controller
0004 arm64: dts: mstar: add M7642 GOP and timing nodes
0005 drm/mstar: add the M7642 GOP KMS driver
0006 MAINTAINERS: add the MStar M7642 GOP display driver
```

New upstream display stack: GOP node with GOP/OSD/STGEN subwindows,
display-timings, CLKGEN0 GOP clock gates, standard GEM DMA primary/overlay
planes, standard CRTC/connector, DRM fbdev emulation, no
simple-framebuffer/shadow plane dependency.

The binding/DTS portions are also present in the clean upstream DTS series
`09-dts-v5`; do not send duplicate copies together.  gflip, pnl timing replay
and Android MI_OSD remain local fallback patches and are not part of this
series.

Validation: `mstar-drm` probes GOP0, connector connected/enabled 1920x1080,
fb0 `mstar-drmdrmfb`; source runs on disp7 (md5
`21a5a97847cc2ea2adbb675e83d625e2`).  GOP0/GOP1/GOP2 gates are exposed by
the CLKGEN0 provider and enabled by the DRM driver through CCF.  The GOP
clock source mux bits are currently left at the bootloader-selected source;
the gate is modeled.

The series was prepared with AI assistance.  The human submitter must add
Signed-off-by; checkpatch currently reports only missing Signed-off-by and
per-patch MAINTAINERS hints.
