# 121 · GPU POWER_CHANGED_ALL 清理候选已构建（待 TV 可测）

vendor `mali_kbase` 的 `kbase_pm_enable_interrupts` 明确执行：

```text
GPU_INT_CLEAR = 0x00010581
GPU_INT_MASK  = 0x00010581
```

之后才允许 GPU 中断/状态机运行；其中包含 POWER_CHANGED_ALL/错误位。
Panfrost 的 `panfrost_gpu_power_on()` 在 L2/SHADER/TILER PWRON 后没有
清 power-changed raw 位。

在稳定 #72 基础上新增：

```c
if (pfdev->comp->gpu_quirks & BIT(GPU_QUIRK_MSTAR_MEMATTR))
    gpu_write(pfdev, GPU_INT_CLEAR, GPU_IRQ_POWER_CHANGED_ALL);
```

内核提交 `93f8dd40c72a`，镜像 md5
`4339bc47140fb0ee06d975496265639b`。

但本轮 TV 主机侧 SSH 路径仍不可用（摄像头/串口证明 TV 在运行），候选
尚未上机测试。TV 当前 mainline #72、p8 stock；摄像头/go2rtc 可用。
下一轮 TV 恢复后先跑此候选；若仍 ACTIVE，再检查 vendor
`kbase_pm_enable_interrupts` 的 GPU_INT_MASK 0x10581 与 IRQ 处理。
