# 243 · Panfrost job IRQ 轮询补丁

## 现状

normal mainline 上 Panfrost 已能 probe：

```text
panfrost 1f340000.gpu: mali-g52 id 0x7402 ...
[drm] Initialized panfrost 1.7.0 for 1f340000.gpu on minor 1
/dev/dri/card1, renderD128, renderD129
```

但三个 handler 共用 GICv2 85，interrupt count 一直为 0：

```text
14: 0 0 0 0 GICv2 85 Level panfrost-gpu, panfrost-mmu, panfrost-job
```

Panfrost 的 `panfrost_gpu_soft_reset()` 本来就是轮询 `GPU_INT_RAWSTAT`，
所以 probe 成功；job 完成仍依赖 `panfrost_jm_irq_handler_thread`。

## 补丁

- `panfrost_device.h` 增加 `struct delayed_work job_poll_work;`
- `panfrost_job.c` 增加 `panfrost_jm_poll_work()`：
  - 2ms 周期读取 `JOB_INT_RAWSTAT`；
  - suspend 时跳过；
  - 调用现有 `panfrost_jm_handle_irqs()`；
  - 重新调度自身。
- `panfrost_jm_init()` 初始化并启动 work；
- `panfrost_jm_fini()` 取消 work。

已重建 `base007ns` 镜像并启动，Panfrost probe 仍正常。

## 未完成验证

rootfs 没有 Mesa/kmscube/modetest，debugfs 也不可用，因此还没有真实 GPU job
来验证 job 完成轮询路径。下一步需要：

1. 交叉编译最小 Panfrost job 测试客户端；或
2. 在 rootfs 加 Mesa/kmscube，触发真实 render job。

MMU fault IRQ 目前也还没加轮询；基本 render job 若没有 fault，先只依赖 job 轮询。

TV 当前 normal mainline（带 job poll），Android full-cap su 仍保留。
