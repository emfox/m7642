# 160 · 跳过 Panfrost PWRON 的 vendor-faithful 实验失败：JOB_POWER_FAULT

按 vendor kbase 反汇编中没有 SHADER_PWRON 字面写入的观察，构造候选：

- MStar 上跳过 `L2_PWRON_LO` / `SHADER_PWRON_LO` / `TILER_PWRON_LO` 写；
- 保留 READY 轮询和 MStar `mstar_pm_on`；
- 内核提交 `58a578b3746b`，镜像 md5
  `bdb205ca8afd93ecc781fa5e451f9b05`。

串口结果：

```text
error powering up gpu tiler
job map js=0 ... pa=0x21fff5c0
job map js=1 ... pa=0x2c616380
gpu sched timeout status=0x41
gpu dbg: JOB_MASK=0x70007 GPU_INT raw=0x0 stat=0x0
         JOB raw=0x30000 stat=0x30000 jsstate=0x0
         pwr sh=0x0/0x0 tr=0x0/0x0 l2=0x0/0x0 tiler=0x0/0x0
js fault: JOB_POWER_FAULT
error powering up gpu L2
error powering up gpu shader
error powering up gpu tiler
```

结论：

- Panfrost 的 L2/SHADER/TILER PWRON 写入是必需的；
- 跳过它们会直接 JOB_POWER_FAULT；
- “vendor kbase 没有 0x180 写”只说明我们还没定位到 vendor 的 core-power
  写入路径，不能据此跳过 Panfrost PWRON；
- 该候选已撤销/不采用。

TV 已 powercycle 回 Android；p8 stock；目标 active。
