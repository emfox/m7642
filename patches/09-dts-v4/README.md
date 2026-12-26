# arm64 DTS v4 — final 5-patch base

Base: Linux v7.4 final. v4 is v3 plus the watchdog Kconfig patch and the UART0 comment cleanup.

Patches:

```text
0001 dt-bindings: vendor-prefixes: add FFalcon Technology  [Acked-by: Conor]
0002 dt-bindings: arm: mstar: add the M7642 and the FFALCON [Acked-by: Conor]
0003 watchdog: msc313e: allow building on ARCH_MSTAR
0004 arm64: dts: mstar: add the M7642 SoC
0005 arm64: dts: mstar: add the FFALCON 65S535D Pro
```

Changes from v3:

- add the watchdog Kconfig patch for ARCH_MSTAR;
- drop the misplaced UART0 register-stride comment from the SoC DTS;
- narrow MAINTAINERS to the M7642 and FFALCON 65S DTS files.

The SoC DTS keeps the existing `mstar,msc313e-wdt` watchdog node; the
Kconfig patch is a separate driver patch.  Display is a separate series.
