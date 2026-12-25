# 217 · 撤销临时实验后的 exact platform/threaded IRQ 仍无 reset IRQ

按源码对齐要求撤销：

- `mstar_gpu_android_pm_state` 11 个 Android PM 状态值；
- platform 的 clk consumer；
- `request_irq` 改为 vendor 同款 `request_threaded_irq(handler, NULL, flags|IRQF_SHARED)`；
- `mstar_platform_init` 改为存 `kbdev->platform_context = mstar_gpu_pm_base()`，
  再 `mstar_gpu_pm_init()` + `get_dram_length()`。

构建并测试后仍：

```text
GPU identified as 0x2 arch 7.4.0 r1p0 status 0
Reset interrupt didn't reach CPU
Late backend initialization failed
```

说明：

- 不是那 11 个 Android PM 状态值；
- 不是 clk consumer；
- 不是 request_irq vs request_threaded_irq；
- exact platform/power/init_registers 后仍无 GPU IRQ 输出；
- 仍需查 7.4 适配层或 MStar GPU IRQ 输出使能本身。

TV 已恢复正常 mainline，Panfrost/DRM 正常。目标 active。
