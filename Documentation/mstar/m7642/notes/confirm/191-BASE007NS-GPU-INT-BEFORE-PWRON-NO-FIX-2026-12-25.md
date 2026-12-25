# 191 · 按 vendor 顺序在 PWRON 前使能 INT 仍不修复

r16p0 `kbase_pm_init_hw` 顺序中，enable interrupts 在 L2/shader PWRON 之前。
候选把 MStar `GPU_INT_CLEAR/MASK=0x10581` 移到 core PWRON 之前：

- 内核提交 `0b602f2839c8`；
- 镜像 md5 `87e8993110cfded951c40c248c581442`；
- 串口仍：

```text
mstar pm masks: core=0xffffffffffffffff shader=0x1 l2=0x1 tiler=0x1
gpu sched timeout status=0x8
GPU_INT raw=0x200
pwr sh=0/0 tr=0/0 l2=1/0
```

结论：

- INT clear/mask 的先后不是根因；
- r16p0 源码可见的 power/reset/INT/config 顺序差异已逐项对齐，仍不启动 job；
- 下一步只能在完整 kbase state machine / MMU / job 路径继续，或改用完整 r16p0 kbase 源码构建，而不是再调这些顺序位。

TV mainline，p8 stock；目标 active。
