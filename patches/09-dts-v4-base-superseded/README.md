# arm64 DTS v4 base — 2026-12-26

Base: Linux v7.4 final. This is the v4 base series after the sent v3; it
does not include display support.

11 patches:

```text
0001 vendor-prefixes
0002 arm/mstar board compatible
0003 eMMC PLL and CLKGEN0 binding
0004 FCIE binding
0005 RCA IR binding
0006 PM RTC binding
0007 GPU clock binding
0008 Mali binding
0009 M7642 SoC DTS
0010 FFALCON 65S535D Pro board DTS
0011 MAINTAINERS base entries
```

The display GOP support is a separate `11-display-dts-v1` series on top of
this base.  The v4 base deliberately has no display memory, simple-framebuffer
or GOP node.  Validation: DTB build and dtbs_check; the only known dtbs_check
warning is the existing serial reg-shift=3 warning.
