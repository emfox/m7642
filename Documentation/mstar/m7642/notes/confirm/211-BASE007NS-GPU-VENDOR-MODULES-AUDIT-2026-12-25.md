# 211 · vendor /vendor/lib/modules 里的 Mali/MStar 模块审计

从 Android 拉取：

```text
/vendor/lib/modules/mali_kbase.ko   (801344 B)
/vendor/lib/modules/mik.ko         (6765864 B)
```

`mali_kbase.ko` 符号：

```text
mstar_platform_init / term / pm_on / pm_off / pm_resume / pm_suspend
kbase_install_interrupts
```

对 `kbase_install_interrupts` 反汇编：

- `request_threaded_irq(irq, handler, NULL, flags|0x80, dev_id)`；
- `0x80` 是 `IRQF_SHARED`，thread_fn 为 NULL，语义等同 `request_irq`；
- 没有显式 `enable_irq`；
- 与 r16 源码行为一致。

`mik.ko` 的 `MI_GI`/`MI_GPIO`/`MI_OS` 是 MStar MI/GPU input 与 OS 中断辅助，
未发现 Mali GPU IRQ route 函数。

仍缺的 IRQ route 不在这些模块里；下一步需继续从 vendor vmlinux/board 初始化代码
找 GIC SPI 53/85 的 route 配置。

TV 已恢复正常 mainline，Panfrost/DRM 正常，IRQ 计数仍为 0。目标 active。
