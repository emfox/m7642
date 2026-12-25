# 182 · 按 vendor 顺序把 GPU 配置移到 power-on 之后仍无修复

vendor `kbase_pm_init_hw` 在 `kbase_pm_clock_on`/`mstar_pm_on` 之后写
JM/SHADER/TILER/L2 配置；mainline 之前在 `panfrost_gpu_power_on()` 最开始
写。候选把 `panfrost_gpu_init_quirks()` 移到 INT clear/mask 之后（PWRON/READY
之后）：

- 内核提交 `5428ddec9e78`；
- 镜像 md5 `675514b1f50c3c7d47b36c5d4d5e08e2`；
- 上机测试仍：

```text
gpu sched timeout status=0x8
GPU_INT raw=0x200 stat=0
JOB raw=0 stat=0 jsstate=0 JS_CMD=0
pwr sh=0/0 tr=0/0 l2=1/0
```

结论：GPU 配置写时序不是根因；JS_CONFIG/affinity/coherency/PWRON/PM 都
已对齐，仍缺的是完整 kbase PM state machine 的 desired/ready/trans 状态。
下一步按完整源码状态机实现，不再做寄存器单点/配置时序实验。

TV mainline，p8 stock；目标 active。
