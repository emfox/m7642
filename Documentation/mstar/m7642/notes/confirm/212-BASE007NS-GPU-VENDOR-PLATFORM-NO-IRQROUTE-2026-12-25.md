# 212 · vendor kbase 平台配置没有 io_resources/IRQ route

检查 vendor `mali_kbase.ko` 符号：

```text
kbase_get_platform_config
mstar_platform_init/term/pm_on/off/resume/suspend
kbase_install_interrupts
```

没有静态 `io_resources` 符号；反汇编 `kbase_install_interrupts` 显示它只是：

```text
request_threaded_irq(irq, handler, NULL, flags|0x80, dev_id)
```

其中 `0x80 = IRQF_SHARED`，没有显式 enable_irq，和 r16 源码一致。

因此：

- Mali/MStar platform 模块不负责 GPU IRQ route；
- `mik.ko` 也不是 Mali GPU IRQ route；
- GPU IRQ route 必须由 MStar 板级/内核中的其他初始化代码或 bootloader 配置决定。

下一步：在 vendor vmlinux/board 文件中查谁设置 GIC SPI 53/85 的 route，或对比 vendor Android 与 mainline 的 GICD_ISENABLER/IRQ target 状态。

TV 当前正常 mainline，Panfrost/DRM 正常。目标 active。
