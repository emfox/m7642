# MStar M7642 Mali GPU (Panfrost) bring-up

```text
patches/gpu-m7642/0001-gpu-panfrost-m7642.patch
```

Adds:

- `drivers/clk/mstar/clk-m7642-gpu.c`: M7642 GPU clock/power provider
  - `compatible = "mstar,m7642-gpu-clock"`;
  - 552 MHz fixed core clock;
  - on enable: one-time MStar GPU PM register init + power-on;
  - on disable: GPU power-off;
- `drivers/clk/mstar/Kconfig` / `Makefile`: `CONFIG_MSTAR_M7642_GPU_CLK`;
- `arch/arm64/boot/dts/mstar/m7642.dtsi`:
  - GPU node `gpu@1f340000`, compatible `arm,mali-bifrost`;
  - three interrupt names `job`, `mmu`, `gpu` all wired to GIC SPI 53
    (hardware IRQ 85), matching the vendor single shared GPU interrupt;
  - fixed 552 MHz clock provider;
  - fixed always-on `mali-supply` regulator.

Required config:

```text
CONFIG_MSTAR_M7642_GPU_CLK=y
CONFIG_DRM_PANFROST=y
CONFIG_REGULATOR=y
CONFIG_REGULATOR_FIXED_VOLTAGE=y
CONFIG_PM=y
```
`CONFIG_PM=y` is required for the runtime suspend/resume power sequencing.
```text
```

Verified result: panfrost probes the Mali-G52 (`id 0x7402`, one shader
core), exposes `/dev/dri/card1` + `/dev/dri/renderD129`, and Mesa 25.0.7
reports `GL renderer: Mali-G52 r1 (Panfrost)` (OpenGL ES 3.1) under Weston
headless.  Runtime PM power-off/on is enabled through `"mstar,m7642-mali"`
+ `GPU_PM_RT`.

**Important known issue:** a real GL workload (`weston-simple-egl`) still
fails with `AS_ACTIVE bit stuck` / `gpu soft reset timed out`; only probe
and EGL/GL renderer initialization are currently proven.  See
`Documentation/mstar/m7642/notes/confirm/60-MSTAR-GPU-PANFROST-STRESS-BLOCKER-2026-12-24.md`.
Details and reverse-engineered register notes: [TECH.md](TECH.md).
