# display DTS v1 — 2026-12-26

Base: `09-dts-v4` base (Linux v7.4 + v4 base). This is a separate display v1
series, not a v5 resend.

4 patches:

```text
0001 dt-bindings: clock: add MStar M7642 GOP clock gates
0002 dt-bindings: display: add MStar M7642 GOP display controller
0003 arm64: dts: mstar: add M7642 GOP and timing nodes
0004 MAINTAINERS: add MStar M7642 GOP display entries
```

The GOP source mux is firmware-selected and is not modeled.  The DTS only
describes the GOP0/GOP1/GOP2 gates and fixed display timing.  The DRM/KMS
driver is in the separate `10-display-drm-kms` series.  Validation: DTB build
and dtbs_check (only the existing serial reg-shift=3 warning).
