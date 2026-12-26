# 09-dts-v5 技术说明

- Clean upstream DTS follows v4's discontiguous memory model, but no longer
  describes simple-framebuffer/display memory;
- GOP node: `compatible = "mstar,m7642-gop"`, `reg = 0x1f200000 0x80000`,
  child `display-timings` with 1920x1080 timing;
- The GOP DRM/KMS driver allocates framebuffer memory via DRM/GEM DMA and uses
  the timing node as its mode;
- The bootloader ECAM/USB/logdump bring-up nodes and earlycon/cma bootargs
  remain excluded;
- v4's display memory patch is superseded for the new DRM path; v4 itself is
  retained as the previous valid DTS snapshot.
