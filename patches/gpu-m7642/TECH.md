# MStar M7642 GPU / Panfrost technical notes

## 1. Why GPU was chosen first

The three remaining major lines were sound (MAD DSP, ~8k lines of vendor
driver plus shared DRAM/mailbox/DSP power), HDMI (zero vendor source), and
GPU.  GPU was the only one with a mature mainline driver already present:
`drivers/gpu/drm/panfrost` supports Mali-G52 Bifrost.  The missing pieces
were MStar platform resources (GPU base/IRQ/clock and PM power sequence),
which could be recovered from the vendor `mali_kbase.ko` module.

## 2. Recovered GPU resources

From the vendor `mali_kbase.ko` pulled from Android `/vendor/lib/modules`:

- GPU register window: `0x1f340000`, size `0x4000`
  (derived from `kbase_get_platform_config`: `mstar_pm_base + 0x340000`,
  end `+0x343fff`).
- Interrupts: vendor resource array has three IRQ slots, all `0x55` = 85.
  In DT this is `GIC_SPI 53` (GIC hwirq 85).  Panfrost expects three
  interrupt names (`job`, `mmu`, `gpu`); all three entries are the same
  vector and panfrost requests them with `IRQF_SHARED`, so all three
  handlers bind to the same GIC line.
- GPU clock: vendor debugfs `gpu_clock` reported 552 MHz.
- GPU power/register sequence: vendor `mstar_platform_init` calls
  `init_registers()` once; `mstar_pm_on` calls `power_on()`;
  `mstar_pm_off` calls `power_off()`.  These write the MStar PM/clock
  register bank below `mstar_pm_base` (physical base `0x1f000000`).

## 3. Ported power/clock driver

`drivers/clk/mstar/clk-m7642-gpu.c` registers a `CLK_OF_DECLARE` clock
provider for `mstar,m7642-gpu-clock`, mapping the PM region
`0x1f000000..0x1f800000`.

- `enable`: first time runs the recovered `init_registers` sequence, then
  `power_on`; subsequent enables run only `power_on`.
- `disable`: runs `power_off`.
- `recalc_rate`: returns 552000000 Hz.

The sequence constants are in the driver.  Important details:

- `0x2211d8`/`0x2211e0` encode GPU/MIU address bits: nibble from
  `0x2025a4`/`0x200da4`, MIU1 bus base `0xA0000000` (`>> 20 = 0xa00`).
- `0x221000` is pulsed clear/set/clear with a 1 us delay;
  `0x2c207c` and `0x2c247c` bit 8 are cleared then set.
- `power_on` clears bits at `0x627184`, `0x206680`, `0x22110c` and
  `0x221000`, delays 1 us, then sets bit 8 at `0x2c207c`/`0x2c247c`.
- Without this sequence, panfrost probe accesses an unpowered/unclocked GPU
  and the board hangs during boot.  With it, probe reaches the GPU ID read
  and succeeds.

DT nodes:

```dts
gpu_clk: gpu-clock@1f000000 {
    compatible = "mstar,m7642-gpu-clock";
    reg = <0x0 0x1f000000 0x0 0x800000>;
    #clock-cells = <0>;
    clock-output-names = "gpu";
};

gpu_reg: gpu-regulator {
    compatible = "regulator-fixed";
    regulator-name = "gpu";
    regulator-min-microvolt = <800000>;
    regulator-max-microvolt = <800000>;
    regulator-always-on;
};

gpu: gpu@1f340000 {
    compatible = "arm,mali-bifrost";
    reg = <0x0 0x1f340000 0x0 0x4000>;
    interrupt-parent = <&gic>;
    interrupts = <GIC_SPI 53 IRQ_TYPE_LEVEL_HIGH>,
                 <GIC_SPI 53 IRQ_TYPE_LEVEL_HIGH>,
                 <GIC_SPI 53 IRQ_TYPE_LEVEL_HIGH>;
    interrupt-names = "job", "mmu", "gpu";
    clocks = <&gpu_clk>;
    mali-supply = <&gpu_reg>;
};
```

Panfrost's default Bifrost compatible needs a `mali` supply; the fixed
regulator is sufficient because M7642 voltage control is not implemented.
No `operating-points-v2` table is provided, so panfrost skips devfreq and
uses the fixed 552 MHz clock.  `power-domains` is omitted (single optional
domain); the explicit clock enable does the power sequence instead.

## 4. Runtime PM power sequencing

The high-level clock enable at probe does not exercise `power_off`/`power_on`
during runtime suspend.  To make panfrost call them, a `mstar,m7642-mali`
compatible entry is wired to `mstar_m7642_data` with `BIT(GPU_PM_RT)`, and
the clock provider no longer sets `CLK_IS_CRITICAL`.  With `CONFIG_PM=y`:

- idle suspend invokes `power_off` -> PM register `0x1f221000=0x0101`,
  `0x1f22110c` bit 3 set;
- runtime resume invokes `power_on` -> `0x1f221000=0x0100`;
- forcing `power/control=on`, reading regs, then `auto` verifies the round
  trip.

## 4.1 Verification

Kernel:

```text
panfrost 1f340000.gpu: clock rate = 552000000
panfrost 1f340000.gpu: mali-g52 id 0x7402 major 0x1 minor 0x0 status 0x0
panfrost 1f340000.gpu: Features: L2:0x07100206 Shader:0x00000002
                           Tiler:0x00000209 Mem:0x1 MMU:0x00002823
                           AS:0xff JS:0x7
panfrost 1f340000.gpu: shader_present=0x1 l2_present=0x1
[drm] Initialized panfrost 1.7.0 for 1f340000.gpu on minor 1
/proc/interrupts:
  14: ... GICv2 85 Level panfrost-gpu, panfrost-mmu, panfrost-job
```

Device nodes: `/dev/dri/card1`, `/dev/dri/renderD129`; `/sys/class/drm/card1/device`
is bound to `panfrost`.

Userspace: Debian trixie arm64 rootfs was temporarily extracted under `/tmp`
on the SSH initramfs image (the mainline image has no eMMC/block driver, so
the Android `/data` rootfs is not visible); chroot + `/dev`/`/proc`/`/sys`
bind mounts, then Weston headless with GL renderer:

```text
weston --backend=headless-backend.so --renderer=gl
EGL version: 1.5
EGL vendor: Mesa Project
GL version: OpenGL ES 3.1 Mesa 25.0.7-2+deb13u1
GL renderer: Mali-G52 r1 (Panfrost)
Using GL renderer
```

Log saved as `m7642-build/logs/weston-gpu.log`.  The temporary rootfs was
removed after the test and the TV was restored to stock Android.

Image: `out/m7642-gpu.img`, md5 `3917a7cb5c09f3dd38a6c91b40c18319`.

## 5. Known blocker: real GPU jobs fail

A real GL workload (`weston-simple-egl`) triggers
`AS_ACTIVE bit stuck` / `gpu soft reset timed out`; panfrost GPU IRQ count
stays 0.  EGL context/GL renderer initialization alone is not sufficient
proof of working rendering.  Tested variants (no dma-ranges, dma-ranges +
coherent, coherent-only, Amlogic G52 power override quirk, forced AArch64
page tables, and an experimental bus-offset page-table patch that oopsed
and was reverted) all fail.  See
`notes/confirm/60-MSTAR-GPU-PANFROST-STRESS-BLOCKER-2026-12-24.md`.

## 6. Limitations / next work

- GPU clock is fixed at 552 MHz; no OPP/DVFS/thermal/voltage control.
- Power sequence is reverse-engineered from the vendor module, not
  upstream-reviewed; suspend/resume and repeated runtime PM need more testing.
- The three panfrost interrupt lines are intentionally the same GIC vector;
  this matches the vendor single-IRQ hardware but is unusual in DT.
- No HDMI audio/video or video decode acceleration; video decode remains the
  MAD/voc DSP line.
- A real 3D application (not only Weston GL renderer/EGL) still deserves a
  longer stress test.
