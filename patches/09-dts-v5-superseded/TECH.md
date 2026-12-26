# 09-dts-v5 技术说明

- Clean upstream DTS follows v4's discontiguous memory model, but no longer
  describes simple-framebuffer/display memory;
- GOP node: `compatible = "mstar,m7642-gop"` with three register windows
  (`0x1f240000+0x3000` GOP banks, `0x1f260000+0x1000` OSD mixer,
  `0x1f262000+0x1000` STGEN/scaler), GOP0/GOP1/GOP2 clock gates and child
  `display-timings` with 1920x1080 timing;
- The GOP DRM/KMS driver allocates framebuffer memory via DRM/GEM DMA and uses
  the timing node as its mode;
- The bootloader ECAM/USB/logdump bring-up nodes and earlycon/cma bootargs
  remain excluded;
- v4's display memory patch is superseded for the new DRM path; v4 itself is
  retained as the previous valid DTS snapshot.
