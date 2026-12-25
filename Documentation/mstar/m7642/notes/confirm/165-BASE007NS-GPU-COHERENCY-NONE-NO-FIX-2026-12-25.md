# 165 · Android COHERENCY_NONE=0x1f 写入后仍不启动 GPU

发现 mainline 与 Android 的 `GPU_COHERENCY_ENABLE` 差异：

```text
mainline 0x304 = 0x0   (ACE_LITE)
Android  0x304 = 0x1f  (COHERENCY_NONE)
```

按 Android 值补写 `COHERENCY_NONE`，但保持前面的 vendor MStar power
序列、Panfrost PWRON、0xE00/0xE10 core state、PWRON 恢复。

候选内核 `98b1953694ed`，镜像 md5
`b5dbaa28a4652ae97f912dd8e2c7f1b8`。上机读回：

```text
0x1f340304 = 0x1f
```

但 GPU 测试仍：

```text
job status=0x8
GPU_INT raw=0x200 stat=0
JOB raw=0 stat=0 jsstate=0 JS_CMD=0
pwr sh=0/0 tr=0/0 l2=1/0
```

结论：coherency 选择不是根因；mainline 的 GPU 状态已与 Android 在
coherency 上对齐，但 job 仍不执行。继续沿 vendor kbase PM/core 状态机
和 MMU/job 路径处理，不再做单点 coherency 调整。

TV mainline，p8 stock；目标 active。
