# MStar M7642 Mali GPU (Panfrost) bring-up

## Patch series

```text
patches/07-gpu/0001-gpu-mstar-add-M7642-Mali-G52-Panfrost-support.patch
patches/07-gpu/0002-gpu-mstar-hwaccel-4level-mmu.patch
```

`0001` adds the initial MStar M7642 GPU clock/power provider, GPU DT node and
Panfrost platform bring-up. `0002` adds the hardware-acceleration fixes:

- MStar 4-level page tables (`va_bits=48`);
- MStar no `IOMMU_CACHE`;
- MMU fault polling in the 2ms job poll work;
- heap BO fault handling: allocate `sgts` if pages already exist, avoid
  refilling pre-populated heap pages.

Detailed notes:

- `Documentation/mstar/m7642/notes/confirm/285-BASE007NS-HWACCEL-REAL-GL-SUCCESS-2026-12-26.md`
- `Documentation/mstar/m7642/notes/confirm/286-BASE007NS-FOLLOWUP-VERIFY-2026-12-26.md`
- `patches/07-gpu/TECH.md`

## Original bring-up additions

- `drivers/clk/mstar/clk-m7642-gpu.c`: M7642 GPU clock/power provider
  - `compatible = "mstar,m7642-gpu-clock"`;
  - 552 MHz fixed core clock;
  - on enable: MStar GPU PM register init + power-on;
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

## Verified result

Kernel #280 (commit `4903c391f9dc`, image
`out/m7642-base007ns.img` md5 `c838cb8599eef336613232dceb98a88c`):

- Panfrost probes the Mali-G52 (`id 0x7402`, one shader core), exposes
  `/dev/dri/card1` + `/dev/dri/renderD129`;
- Mesa 25.0.7 reports `GL renderer: Mali-G52 r1 (Panfrost)` (OpenGL ES 3.1)
  under Weston headless with `Using GL renderer`;
- `weston-simple-egl` runs successfully with:
  ```text
  gpu sched timeout = 0
  already_owned = 0
  soft/hard reset = 0
  ```
- 3 concurrent `weston-simple-egl` clients (multi-context) for 8 s:
  timeout/already/reset all 0;
- runtime PM `auto` -> `suspended` -> GL resume -> `active`:
  timeout/already/reset all 0.

Audio/HDMI status at this verification point: mainline has no
`/proc/asound` or `/sys/class/sound`, and dmesg has no audio/HDMI driver
messages. `mstar-drm` card0 display is present. Audio and HDMI RX/TX were
not ported in this GPU series; see the audio/HDMI research note for the
separate larger effort.
