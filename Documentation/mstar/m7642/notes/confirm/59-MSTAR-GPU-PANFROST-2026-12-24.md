# 59 · 2026-12-24 MStar M7642 GPU（Mali-G52 / Panfrost）初步打通

> 用户在声音 / HDMI / 硬件加速三条线中要求先做相对最不难的一条。
> 选择 GPU：主线已有 Panfrost Bifrost 驱动，只缺 MStar 平台 clock/power
> 和资源描述；声音是 MAD DSP 大工程，HDMI 零源码。

## 1. 资源逆向

从 Android 拉出的 `vendor/lib/modules/mali_kbase.ko`（保留符号）确认：

- GPU 寄存器窗口：`0x1f340000`，大小 `0x4000`；
- GPU 中断：厂方 3 个 IRQ 资源均为 `0x55`（85），即
  `GIC_SPI 53`，三路共享同一 GIC line；
- 厂方 `mstar_platform_init` 调 `init_registers()`；
  `mstar_pm_on/off` 调 `power_on/power_off()`，操作
  `mstar_pm_base`（物理 `0x1f000000`）的 PM/clock 寄存器；
- MIU1 bus base `0xA0000000`；
- vendor debugfs `gpu_clock` = 552 MHz。

## 2. 实现

- 新增 `drivers/clk/mstar/clk-m7642-gpu.c`：
  - `CLK_OF_DECLARE` 提供 `mstar,m7642-gpu-clock`；
  - 552 MHz fixed rate；
  - `enable` 第一次跑厂方 init 序列，之后每次 `power_on`；
  - `disable` 跑 `power_off`。
- DTS：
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
      regulator-always-on;
  };
  gpu: gpu@1f340000 {
      compatible = "arm,mali-bifrost";
      reg = <0x0 0x1f340000 0x0 0x4000>;
      interrupts = <GIC_SPI 53 ...> x3;
      interrupt-names = "job", "mmu", "gpu";
      clocks = <&gpu_clk>;
      mali-supply = <&gpu_reg>;
  };
  ```
- 配置：
  `CONFIG_MSTAR_M7642_GPU_CLK=y`
  `CONFIG_DRM_PANFROST=y`
  `CONFIG_REGULATOR=y`
  `CONFIG_REGULATOR_FIXED_VOLTAGE=y`
- 补丁：`patches/gpu-m7642/0001-gpu-panfrost-m7642.patch`；
  技术细节：`patches/gpu-m7642/TECH.md`。

## 3. 验证

Kernel log：

```text
panfrost 1f340000.gpu: clock rate = 552000000
panfrost 1f340000.gpu: mali-g52 id 0x7402 major 0x1 minor 0x0 status 0x0
panfrost 1f340000.gpu: Features: ... shader_present=0x1 l2_present=0x1
[drm] Initialized panfrost 1.7.0 for 1f340000.gpu on minor 1
/proc/interrupts:
  14: ... GICv2 85 Level panfrost-gpu, panfrost-mmu, panfrost-job
```

设备：

```text
/dev/dri/card1
/dev/dri/renderD129
```

用户态（Debian trixie arm64 rootfs 临时解到 mainline initramfs 的 `/tmp`，
chroot + bind /dev /proc /sys）：

```text
weston --backend=headless-backend.so --renderer=gl
EGL version: 1.5
EGL vendor: Mesa Project
GL version: OpenGL ES 3.1 Mesa 25.0.7-2+deb13u1
GL renderer: Mali-G52 r1 (Panfrost)
Using GL renderer
```

日志：`m7642-build/logs/weston-gpu.log`；临时 rootfs 已删除。

镜像：

```text
out/m7642-gpu.img
md5 3917a7cb5c09f3dd38a6c91b40c18319
```

## 4. 注意/边界

- 裸 panfrost、无 MStar PM/clock 序列时启动会卡死（GPU 未上电/时钟）；
  加上 clock provider 的 init+power_on 后 probe 成功。
- panfrost 三路 IRQ 名（job/mmu/gpu）必须都给，且本机三路是同一个
  GIC 85；panfrost 使用 `IRQF_SHARED`。
- 需要 `mali-supply`，当前用 fixed always-on 0.8V dummy regulator；
  `power-domains` 未提供，clock enable 里做电源序列。
- 无 OPP/devfreq/thermal/电压调节；固定 552 MHz。
- 只验证了 Weston headless GL / EGL 渲染上下文；真实 3D 应用压测、
  suspend/resume、runtime PM 反复开关还需后续验证。


## 5. 后续更正（2026-12-24 17:24）

继续 stress 后发现真实 GL job 仍失败（`AS_ACTIVE bit stuck` / reset timeout）。
本记录中的 Mesa `GL renderer: Mali-G52 r1 (Panfrost)` 只证明 EGL/GL 初始化，
不能作为完整硬件渲染验收。已补做 runtime PM 验证，详见
[60-MSTAR-GPU-PANFROST-STRESS-BLOCKER-2026-12-24.md](60-MSTAR-GPU-PANFROST-STRESS-BLOCKER-2026-12-24.md)。
