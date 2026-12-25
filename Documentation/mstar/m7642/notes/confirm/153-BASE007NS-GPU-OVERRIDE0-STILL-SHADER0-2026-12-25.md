# 153 · Android override0 + INT_CLEAR/MASK 仍 SHADER_PWRACTIVE=0

候选 #93：

- 去掉 `GPU_PWR_KEY`/`GPU_PWR_OVERRIDE1`（Android 值为 0）；
- `MStar quirk` 保留 `GPU_INT_MASK=0x10581`；
- `panfrost_gpu_power_on()` 末尾写 `INT_CLEAR/MASK=0x10581`；
- 内核提交 `cfb8e2337de4`，镜像 md5
  `d1a100134b791d6fbcf92798c90157b3`。

串口测试结果：

```text
gpu sched timeout, status=0x8
gpu dbg:
  JOB_MASK=0x70007 GPU_INT raw=0x200 stat=0x0
  JOB raw=0x0 stat=0x0 jsstate=0x0 JS_CMD=0x0
  pwr sh=0x0/0x0 tr=0x0/0x0 l2=0x1/0x0 tiler=0x0/0x0
test_rc=0
```

对比 Android：

```text
GPU_INT raw/stat: 0x200/0  (已一致)
L2_PWRACTIVE: 1            (已一致)
SHADER_PWRACTIVE: mainline 0, Android 1
```

结论：

- override1 不是原因；
- INT_CLEAR/MASK 只解决了 INT/POWER_CHANGED 状态，不解决 job；
- 剩下需要查的是 **SHADER_PWRACTIVE 为什么在 SHADER_READY=1 时仍为 0**；
- 可能与 `GPU_PWR_OVERRIDE0`、shader 电源/时钟控制或 kbase_pm_init_hw 的另一个 MStar 寄存器有关。
