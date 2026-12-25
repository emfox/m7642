# 187 · job submit 前重放 GPU power_on 仍不修复

r16p0 source `kbase_pm_shaders_update_state` 在 core request 时若 ready
不到位会再次 `ACTION_PWRON`。按此在 MStar `panfrost_job_hw_submit()` 的
`pm_runtime_get_sync()` 之后调用一次 `panfrost_gpu_power_on()`（L2/shader/
tiler + READY + INT）。

- 内核提交 `14435f8c8461`；
- 镜像 md5 `67aad8fedde4bd35ed328cdc85d88f22`；
- 串口仍：

```text
mstar pm masks: core=0xffffffffffffffff shader=0x1 l2=0x1 tiler=0x1
job status=0x8 ACTIVE
GPU_INT raw=0x200
pwr sh=0/0 tr=0/0 l2=1/0
```

结论：

- job 时重放 MStar PWRON 序列无效；
- mask 正确、PWRON 写入正常；
- 仍不是“job 期间没重新请求 core power”；
- 下一步只能继续完整 state-machine/硬件状态差异。

TV mainline，p8 stock；目标 active。
