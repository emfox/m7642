# 152 · GPU INT 已对齐 Android，但 SHADER_PWRACTIVE 仍为 0

候选：

- 基于 #76；
- MStar quirk 增加稳定 `GPU_PWR_KEY` / `GPU_PWR_OVERRIDE1=0x200fff`；
- `panfrost_gpu_power_on()` 末尾写 `GPU_INT_CLEAR=0x10581`、
  `GPU_INT_MASK=0x10581`；
- 内核提交 `5736134a1c35`，镜像 md5
  `d768e8df02b08d2d3e6f4d9475790e79`。

通过 `ws.sh verify` 上机并抓串口，GPU 测试完整执行（test_rc=0），日志：

```text
gpu sched timeout, js=1, config=0x3b00, status=0x8
gpu dbg: JOB_MASK=0x70007 GPU_INT raw=0x200 stat=0x0
         JOB raw=0x0 stat=0x0 jsstate=0x0 JS_CMD=0x0
         pwr sh=0x0/0x0 tr=0x0/0x0 l2=0x1/0x0 tiler=0x0/0x0
```

与 Android 的对比：

```text
Android: GPU_INT_RAWSTAT=0x200, SHADER_PWRACTIVE=1, L2_PWRACTIVE=1
mainline: GPU_INT raw=0x200, stat=0x0, pwr sh=0, l2=1
```

结论：

- 之前 #76 的 `GPU_INT raw=0x600, stat=0x400`（POWER_CHANGED_ALL 未清）
  已被本次 `INT_CLEAR/MASK=0x10581` 消除；
- 现在 mainline 的 GPU_INT 状态已经与 Android active 状态一致，但 job 仍
  `ACTIVE`；
- 剩余最关键差异是 **SHADER_PWRACTIVE=0**（Android=1），L2 已 active；
- 问题已从 IRQ/INT 收敛到 shader power/clock 状态机，而不是 job INT
  mask。
