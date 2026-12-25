# 156 · 按 vendor MStar PM 完整序列移植后仍 SHADER_PWRACTIVE=0

从 `analysis/mali_kbase.ko` 反汇编得到 vendor 路径：

```text
mstar_pm_on -> power_on
mstar_pm_off -> power_off
mstar_pm_suspend -> power_off
mstar_pm_resume -> init_registers + power_on
```

`init_registers` 的完整 vendor 序列包含：

```text
0x2c1e0c / 0x2c1e10
0x2211d4 / d8 / dc / e0
0x2211a8 / 0x221180 / 0x221184
0x221104 / 0x2066fc（条件）
0x22112c / 0x206680
0x221000
0x2c207c / 0x2c247c
```

其中 vendor 的 `0x2211dc/0x2211e0` 使用 `MIU1_BASE >> 20` 动态值，不是
Android 快照里的 `0xFFFF`；mainline 已按 vendor 改回并保留 `power_on`
时序（#95 内核 `c843d5a2a483`，镜像 md5
`93b354ecd6a1e1a7317d837894c2ed05`）。

上机结果仍是：

```text
gpu sched timeout, status=0x8
GPU_INT raw=0x200 stat=0x0
JOB raw=0 stat=0 jsstate=0 JS_CMD=0
pwr sh=0 / 0, tr=0 / 0, l2=1 / 0
```

即：

- 按 vendor MStar clock/power 流程初始化后，`SHADER_PWRACTIVE` 仍为 0；
- 问题不在 `mstar_pm_on`/`power_on`/`init_registers` 的单个寄存器值；
- vendor 的 shader power/core 状态路径位于 `mali_kbase` 的
  `kbase_pm_init_hw` + `kbase_pm_update_state` + core config/电源状态机；
- 下一步应完整移植/对照 kbase PM 状态机序列，而不是继续逐个 MStar PM
  寄存器对齐。

TV 当前 mainline 候选，p8 stock；目标 active。
