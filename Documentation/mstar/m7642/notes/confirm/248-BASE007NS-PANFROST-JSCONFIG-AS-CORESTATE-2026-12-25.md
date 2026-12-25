# 248 · vendor/Panfrost JS_CONFIG、AS 和 corestate 对照

## vendor 活动态

在 Android GPU active（mali IRQ 计数变化）时读：

```text
corestate:
  0xE00=1, 0xE10=1, 0xE20=0, 0xE30=0, 0xE40=0

JS slot:
  JS_HEAD      = 0xef99ee80
  JS_TAIL      = 0xef99ee80
  JS_AFFINITY  = 0x1
  JS_CONFIG    = 0x7001   (AS=1, no START_FLUSH, no JOB_CHAIN_FLAG)
  JS_STATUS    = 0
  JS_COMMAND   = 0
```

## Panfrost 对齐后的结果

- 保留 AS0，强制使用 AS1；
- MStar JS_CONFIG 改为 `0x7001`（只保留 END_FLUSH + THREAD_PRI，去掉 START_FLUSH 和 JOB_CHAIN_FLAG）；
- 去掉 job 提交时的 MStar power_on 重放后 `JOB_MASK` 恢复为 `0x70007`；
- 去掉 `mstar_gpu_pm_resume()` 调用后仍可 probe；
- null job 结果仍为：

```text
JS start: head_next=0, head=0x2000000, status=0x8 ACTIVE
          cmd_next=0, cfg_next=0x7001
          sh_ready=1, sh_active=0
timeout: JOB_MASK=0x70007, JOB raw=0, JS_CMD=0, GPU_INT raw=0x600
```

因此 **corestate、JS_CONFIG、AS 已经和 vendor 活动态对齐**，仍不执行 job。
剩余可能是 vendor kbase 的完整 core/JS 状态推进、JS feature/config 条件或
GPU job 执行前置状态，不能再用 JS_CONFIG/corestate 常量解释。

TV 当前 normal mainline（#192 之后的 AS1/JS_CONFIG 镜像），Android full-cap su 保留。
