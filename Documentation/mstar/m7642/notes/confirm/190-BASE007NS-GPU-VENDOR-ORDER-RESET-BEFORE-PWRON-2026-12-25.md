# 190 · vendor 顺序 power→reset→config→PWRON 仍不修复

按 r16p0 `kbase_pm_init_hw`：

```text
MStar power_on
  -> soft reset
  -> config/coherency
  -> interrupts
  -> L2/shader PWRON
```

候选把 `panfrost_gpu_soft_reset()` 恢复到 `panfrost_gpu_power_on()` 之前，并
保留配置在 PWRON 之后：

- 内核提交 `16d1e528af64`；
- 镜像 md5 `3ef0d8cdca0631278140f1c5c9281eb5`；
- 串口仍：

```text
mstar pm masks: core=0xffffffffffffffff shader=0x1 l2=0x1 tiler=0x1
gpu sched timeout status=0x8
GPU_INT raw=0x200
pwr sh=0/0 tr=0/0 l2=1/0
```

结论：

- 完整 power→reset→config→PWRON 时序仍不够；
- 继续在状态机/MMU/job 路径，而不是再调顺序；
- 下一步应按 r16p0 的完整 kbase state machine 建立驱动状态字段，或评估
  直接构建/移植完整 kbase。

TV mainline，p8 stock；目标 active。
