# 10-display-drm-kms

Base: Linux 7.4 + earlier M7642 series (display branch based on 690d917ef0db).

Patches:

```text
0001 dt-bindings: display: add the MStar M7642 GOP display controller
0002 arm64: dts: mstar: add M7642 GOP and timing nodes
0003 drm/mstar: add the M7642 GOP KMS driver
0004 MAINTAINERS: add the MStar M7642 GOP display driver
```

New upstream display stack: GOP node with GOP/OSD/STGEN subwindows, display-timings, standard GEM DMA primary/overlay planes, standard CRTC/connector, DRM fbdev emulation, no simple-framebuffer/shadow plane dependency.

The binding/DTS portions are also present in the clean upstream DTS series
`09-dts-v5`; do not send duplicate copies together.  gflip, pnl timing replay
and Android MI_OSD remain local fallback patches and are not part of this
series.

Validation: `mstar-drm` probes GOP0, connector connected/enabled 1920x1080,
fb0 `mstar-drmdrmfb`; source runs on disp6 (md5
`bcf597f9b30f891037ffccf6d45e22a1`).

The series was prepared with AI assistance.  The human submitter must add
Signed-off-by; checkpatch currently reports only missing Signed-off-by and
per-patch MAINTAINERS hints.
