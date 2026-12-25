# 244 · Panfrost null job 超时与 GPU power 边界

## 已验证

Panfrost probe 成功，`/dev/dri/renderD129` 可用，三个 handler 在 GICv2 85
（IRQ 计数 0）。自定义 null job 提交成功，scheduler 进入 `panfrost_job_run`：

```text
job map js=0 as=0 va=0x2000000 pa=...
gpu sched timeout, js=0, config=0x7b00, status=0x8,
head=0x2000000, tail=0x2000000
gpu dbg: JOB_MASK=0x70007 GPU_INT raw=0x200 ... JOB raw=0x0 stat=0x0
jsstate=0x0 JS_CMD=0x0 pwr sh=0x0/0x0 tr=0x0/0x0 l2=0x1/0x0 tiler=0x0/0x0
```

所以 job 不是没提交，而是 GPU 没有启动/完成；`shader/tiler` 仍 inactive。

## 已尝试（均未改变结果）

- 在 Panfrost MStar power_on 中调用 `mstar_gpu_pm_power_on`；
- 改调用 `mstar_gpu_pm_resume`（init_registers + power_on）；
- 调用导出的 Android 活动态 PM 状态（含 0x221030=7）；
- 写 `GPU_PWR_KEY_UNLOCK`、`GPU_PWR_OVERRIDE1`；
- 设置 `0x1F20104C` bit12（`0x1000` 可读回，但 job 仍超时）；
- JS0/FS 与 JS1 两种 slot 都超时；
- job_descriptor_size=0/1 都超时。

## 事故记录

在 GPU 掉电状态下用 devmem 读 `0x1f340050` 时总线挂死，SSH/ADB 失联，
powercycle 后恢复。不要再对掉电 GPU 区域做 devmem 读。

## 结论

Panfrost 的 reset 不需要 reset IRQ，job 需要 job IRQ/轮询；当前轮询代码已加，
但 GPU core 本身在 MStar 集成下没有进入 ready 状态，属于 MStar GPU 上电/时钟
初始化缺失，不是单纯 IRQ 问题。需要 vendor MStar GPU power/clock 序列或
MStar kbase platform 源码继续。

TV 当前 mainline（带 Panfrost poll/power 试验），Android full-cap su 保留。
