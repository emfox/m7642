# 55 · 2026-12-24 声音 / HDMI / 硬件加速调研与暂缓结论

> 按用户优先级顺序：输入 → 声音 → HDMI → 硬件加速 → 其它。
> 输入已实现 `patches/input-ir/`；本轮调研后，声音、HDMI、硬件加速均属于
> 现阶段困难较大，暂缓；转“其它”并实现了 RTC（`patches/rtc-m7642/`）。

## 1. 声音：暂缓

- 厂方音频是 **MStar MAD 音频 DSP**，不是简单 I2S codec：
  - 驱动 `drivers/mstar2/drv/alsa_audio_driver/mdrv_audio.c` 2204 行；
  - HAL `drivers/mstar2/hal/m7322/alsa_audio_driver/mhal_audio.c` 5040 行；
  - Android 设备为 `MStar-MAD-No_00` / `voc_snd_card`。
- 依赖：
  - DSP2 共享 DRAM（3 MB）、mailbox、DMA reader 1-4、PCM capture 1-3；
  - 多份共享缓冲地址/大小需要通过 mailbox 或固定寄存器配置；
  - 需要音频 DSP/时钟/供电与后端输出路由（TV 功放/PM51）一起建立；
  - 没有 mainline 驱动，linux-chenxing 参考树也没有可用的 M7642 音频驱动。
- 结论：不是单文件、短周期可加的 driver；需要完整 MAD DSP 移植和实机
  路由验证，暂缓到后续专门音频阶段。

## 2. HDMI：暂缓

- 现有调研明确：HDMI RX/TX 两条链路**零厂商源码**，只有二进制/寄存器
  推断；`hdmi` 节点、DDC/EDID、HPD、HDMI 音频回传均无 mainline 驱动。
- 结论：现阶段不可直接实现，暂缓。

## 3. 硬件加速：暂缓

- GPU 为 Mali-G52（Bifrost）；主线有 panfrost 支持，但本机缺：
  - GPU clock/power/reset 的 MStar 私有 CLKM 描述；
  - GPU 供电/域控与 DVFS 先决条件；
  - 没有可直接复用的 mainline M7642 GPU 节点。
- 视频解码/加速是同一 MAD/voc DSP 体系，难度与声音线重叠。
- 结论：先找 clock/power 与 GPU 节点证据才可能上 panfrost；当前暂缓。

## 4. 其它：RTC 已实现

- 先做了低风险、可独立验证的 MStar M7642 PM RTC：
  - `patches/rtc-m7642/0001-rtc-mstar-m7642.patch`
  - 已实际读取 2026-12-24 的 RTC epoch（1798096944），与 Android
    RTC 时间推进一致，`hctosys` 成功。
- 技术细节见 `patches/rtc-m7642/TECH.md`。

## 5. 优先级状态

| 子系统 | 本轮结果 |
|---|---|
| 输入/遥控 IR | ✅ 第一批实现并验证（evdev + Weston/Flex Launcher） |
| 声音 MAD/voc | ⏸ 调研后暂缓（需完整 DSP/音频子系统工程） |
| HDMI | ⏸ 零源码、暂缓 |
| 硬件加速 GPU/视频 | ⏸ 缺 clock/power/DSP 先决，暂缓 |
| 其它 RTC | ✅ 实现并验证 |

## 6. 其它候选的快速 triage（做完 RTC 后）

- **PWM/背光**：vendor `mstar_backlight` 依赖通用 PWM provider，但 vendor 树
  `drivers/mstar2/drv/pwm/` 只有 Kconfig、没有 MStar PWM 控制器实现；背光还
  牵涉 PM51/面板控制。暂缓。
- **I2C**：mainline 没有 M7642 I2C controller driver；vendor IIC 是私有
  寄存器块，当前没有立即要用的板上外设，暂缓，等需要 tuner/DDC 时再做。
- **LED/PM51 mailbox**：走 PM51 MCU 命令队列，属于电源/PM51 线，不是当前
  可直接独立完成的小驱动。
- **Watchdog**：mainline 已有 `mstar,msc313e-wdt` 驱动，本机 DTS 已使用；
  属于已有能力，不需要重复实现。
- **其它可做的下一步**：RTC alarm/wakeup IRQ（需要接 PM sleep interrupt），
  或在需要时把输入 IR 的物理遥控全键盘表补全。


## 更新：GPU 线后续已推进

2026-12-24 晚已从 vendor `mali_kbase.ko` 恢复 GPU PM/clock 序列，
M7642 Mali-G52 Panfrost 已 probe 并由 Mesa 报告 `Mali-G52 r1 (Panfrost)`；
详情见 [59-MSTAR-GPU-PANFROST-2026-12-24.md](59-MSTAR-GPU-PANFROST-2026-12-24.md)。
声音/HDMI 仍按上文暂缓。
