# 80 · base007-ns GPU：job ACTIVE 的 JOB/GPU/电源寄存器现场

## 1. 已上机的 job 寄存器 dump

镜像 `e4e4a3c8575a`（#40，02:31:09，运行于 base007-ns 容器）在 job
超时时打印：

```text
gpu sched timeout, js=1, config=0x7f00, status=0x8, head=0xa104380, tail=0xa104380
gpu dbg: GPU_INT raw=0x600 stat=0x0 fault=0x0/0x0:0x0
         JOB raw=0x0 stat=0x0 jsstate=0x0 JS_CMD=0x0
         pwr sh=0x0/0x0 tr=0x0/0x0 l2=0x1/0x0 tiler=0x0/0x0
```

读数含义：

- `GPU_INT_RAWSTAT=0x600`：仅 POWER_CHANGED/POWER_CHANGED_ALL 位；
- `GPU_INT_STAT=0`，`JOB_INT_RAWSTAT=0`，`JOB_INT_STAT=0`：
  **JOB 中断没有产生**，与 `/proc/interrupts` 的 GPU 中断计数 0 一致；
- `GPU_FAULT_STATUS=0`、fault address=0：**没有 GPU fault**；
- `JS_STATUS=0x8` = `DRM_PANFROST_EXCEPTION_ACTIVE`；
- `JS_HEAD_LO == JS_TAIL_LO`，`JS_COMMAND=0`：slot 已接受/消费启动命令，
  但没有进入可完成状态；
- `SHADER_PWRACTIVE_LO=0`、`TILER_PWRACTIVE_LO=0`，
  `L2_PWRACTIVE_LO=1`：只有 L2 处于 active 状态，shader/tiler 没有开始执行
  或未上电/未运行；
- `SHADER_PWRTRANS=0`、`TILER_PWRTRANS=0`：没有正在进行的电源转换。

空闲时再读：

```text
0x1f340100 SHADER_PRESENT_LO = 0x1
0x1f340140 SHADER_READY_LO   = 0x1
0x1f340200 SHADER_PWRTRANS   = 0
0x1f340240 SHADER_PWRACTIVE  = 0
0x1f340260 L2_PWRACTIVE      = 0
```

所以不是 `SHADER_PWRON` 没写入或 READY 没置位；更像是 job 没有真正进入
shader/tiler 执行，或者 MStar 的 shader 时钟/电源控制还有一个独立门控。

## 2. 已构建的下一 debug 镜像

`75ce75d9ea8e test: print GPU job IOVA-to-PA translation before submit`：

- 在 `panfrost_job_hw_submit` 提交前打印 `job->jc` 的
  `iova_to_phys` 结果、AS 号和 `transtab`；
- 用于确认 job 描述符在软件页表中的 PA，是否仍是高地址/错地址；
- 镜像 md5 `fe5f4c6d1017e113bd90471ef8aa6ff1`。

该镜像已构建，尝试通过 p26 + BCB 安装，但电视重启后再次离线，尚未取到
`job map` 输出。

## 3. 下一步

1. 电视恢复后先取 `job map`：
   - 如果 `pa` 是高地址或 0：检查/修正 GEM buffer 的 DMA/页表绑定；
   - 如果 `pa` 正常：重点转向 shader/tiler 电源/时钟与 MStar PM 寄存器。
2. 对照 Android 活跃 job 的 GPU 寄存器：
   - `SHADER_PWRACTIVE`、`TILER_PWRACTIVE`、`L2_PWRACTIVE`；
   - `JS_CONFIG/JS_CONFIG_NEXT/JS_FEATURES`；
   确认厂方 job 运行时 shader PWRACTIVE 是否为 1，以及是否需要
   `GPU_PWR_KEY`/`GPU_PWR_OVERRIDE` 或 MStar PM 额外门控。
3. 如 job map 正常，再检查 `GPU_SHADER_CONFIG/JM_CONFIG` 与厂方
   `JS_CONFIG` bit15 (`DISABLE_DESCRIPTOR_WR_BK`) 的差异。

记录：

```text
m7642-build/logs/dmesg-gpu-jobdbg.txt
m7642-build/logs/gpu-test-jobdbg.log
```
