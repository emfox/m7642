# 213 · mik.ko MI_GI/MI_OS 不负责 GIC GPU IRQ route

反汇编 vendor `mik.ko`：

```text
MI_GI_Init
MI_GI_Open
MI_OS_AttachInterrupt
MI_OS_EnableInterrupt
```

发现：

- `MI_GI_Init` 通过 `find_symbol` 解析外部 GPU input 函数，并做 MI/GPU
  input buffer 初始化；
- `MI_OS_AttachInterrupt` / `MI_OS_EnableInterrupt` 处理 MStar 内部
  IRQ 编号范围（`<= 0x1e8`），最终调用 `MsOS_AttachInterrupt`；
- 不是 GIC SPI 53/85 的 GPU IRQ route。

结合前面 vendor `mali_kbase.ko`：

```text
request_threaded_irq(irq, handler, NULL, flags|IRQF_SHARED, dev_id)
```

也没有 route 配置。

因此 IRQ route 既不在 Mali 模块，也不在 `mik.ko` 的 MI_GI/MI_OS 中，
需要在 MStar 板级/内核其他初始化代码或 bootloader 中继续找。

TV 已恢复正常 mainline，Panfrost/DRM 正常，GPU IRQ 计数仍为 0。目标 active。
