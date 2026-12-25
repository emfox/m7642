# 250 · Panfrost JS/AS 对齐后仍不执行，PLL 状态位不可简单写

vendor active 与 Panfrost 对照：

```text
vendor GPU active:
  corestate 0xE00=1, 0xE10=1, 0xE20=0, 0xE30=0, 0xE40=0
  JS_CONFIG=0x7001 (AS=1)
  JS_HEAD=JS_TAIL=0xef99ee80

Panfrost:
  corestate 0xE00=1, 0xE10=1, 0xE20=0, 0xE30=0, 0xE40=0
  JS_CONFIG=0x7001 (AS=1) / AS0 0x7000 都试过
  JS_HEAD=0x2000000, JS_STATUS=0x8 ACTIVE
  JOB raw=0, JS_CMD=0, sh_active=0
```

去掉 job 提交时的 MStar power 重放后 JOB_MASK 恢复为 0x70007；去掉
`mstar_gpu_pm_resume()` 后仍可 probe；AS0/AS1 两种都试过，仍 timeout。

PLL 状态：

```text
vendor 0x1F20104C = 0x3003
mainline 0x1F20104C = 0x2003
MStar driver RMW 只置 bit12 后读回 0x0003（bit13 被清）
```

因此 0x20104C 的 bit12/13 看起来是只读 PLL 状态，不能通过直接 RMW 设置。
若主线的 GPU PLL 没有像 vendor 一样锁定，job 可能停在 ACTIVE 而 shader 不执行。
下一步应找 vendor MStar GPU PLL/clock 初始化，而不是继续改 JS_CONFIG。

TV 当前 normal mainline，Android full-cap su 保留。
