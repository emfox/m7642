# 249 · vendor/Panfrost JS 状态对齐后仍不执行

在 vendor Android GPU active（mali IRQ 计数变化）时读取：

```text
corestate: 0xE00=1, 0xE10=1, 0xE20=0, 0xE30=0, 0xE40=0
JS: JS_HEAD=JS_TAIL=0xef99ee80
    JS_AFFINITY=0x1
    JS_CONFIG=0x7001 (AS=1)
    JS_STATUS=0
```

Panfrost 已做对应调整：

- 保留 AS0，普通 context 强制 AS1；
- MStar JS_CONFIG 改为 0x7001（去掉 START_FLUSH 和 JOB_CHAIN_FLAG）；
- 去掉 job 提交时的 MStar power_on 重放后，timeout dump 的 JOB_MASK
  从 0 恢复为 0x70007；
- 去掉 `mstar_gpu_pm_resume()` 调用后仍可 probe。

但 null job 仍：

```text
JS start: head_next=0, head=0x2000000, status=0x8 ACTIVE
          cmd_next=0, cfg_next=0x7001
          sh_ready=1, sh_active=0
timeout: JOB_MASK=0x70007, JOB raw=0, JS_CMD=0
```

所以 JS_CONFIG、AS 编号、corestate 都已经和 vendor 活动态一致，job 仍不进入
shader 执行。剩余是 vendor kbase 更上层的 JS/core 状态机或 job 执行前置条件。

TV 当前 normal mainline（AS1/0x7001 调整），Android full-cap su 保留。
