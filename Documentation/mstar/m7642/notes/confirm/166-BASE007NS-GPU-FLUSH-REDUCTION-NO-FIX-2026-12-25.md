# 166 · 恢复 FLUSH_REDUCTION 后 job config 接近 Android，但仍 ACTIVE

按 vendor `kbase_job_hw_submit` 对比 mainline Panfrost，发现 Android job
`JS_CONFIG=0x7b00`；mainline 为 MStar 特意跳过 `FLUSH_REDUCTION`，实际
`0x3b00`。

候选去掉 MStar 的 flush-reduction/flush-id 跳过：

- 内核提交 `61872255e6c0`；
- 镜像 md5 `0543ed8b59196f665d21c6c90a2885f3`；
- 上机后 job config：

```text
0x7300 / 0x7b01   （原来 0x3300 / 0x3b00）
```

已经接近 Android 的 `0x7b00`，但串口仍：

```text
gpu sched timeout, status=0x8
GPU_INT raw=0x200 stat=0
JOB raw=0 stat=0 jsstate=0 JS_CMD=0
pwr sh=0/0 tr=0/0 l2=1/0
```

结论：

- job 配置位/FLUSH_REDUCTION 不是唯一缺口；
- mainline 仍停在 `JS_STATUS=0x8 ACTIVE`，shader 未 active；
- 下一步应沿 job submission 的剩余差异（affinity/config/flush/AS）或 vendor
  `kbase` 的 job/PT 路径继续逐个函数比较，而不是回到电源单点。

TV mainline，p8 stock；目标 active。
