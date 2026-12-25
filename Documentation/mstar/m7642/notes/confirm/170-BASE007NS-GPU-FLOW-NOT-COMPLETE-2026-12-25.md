# 170 · 更正：vendor GPU 流程并未完整复刻

## 结论

**没有完整复刻。**

前面几轮仍在做单个/一组寄存器值试验（0xE00/0xE10、coherency、PM 全窗口、
JS_CONFIG 等），这些不是按 vendor 调用链完整移植。vendor kbase 的
`kbase_pm_update_state` 状态机及其 core-state helper 没有完整实现。

## 当前完成度清单

### 已按 vendor 完整移植

```text
mstar_pm_on/off/resume/suspend
init_registers
power_on
power_off
```

（从 `mali_kbase.ko` 的 `mstar_pm_on -> power_on`、`mstar_pm_resume ->
init_registers + power_on` 反汇编得到。）

### 只读过、未完整移植

```text
kbase_pm_do_poweron
kbase_pm_clock_on
kbase_pm_init_hw
kbase_pm_enable_interrupts / disable_interrupts
kbase_pm_update_state
kbase_pm_update_cores_state / _nolock
3dae0 / 3d2ac / 3d350 / 3d808 core-state helpers
kbase_pm_ca_get_core_mask
kbase_job_hw_submit
```

### 错误做法（已停止）

- 写 `0xE00/0xE10` 两个值当作 core-state；
- 单独写 `COHERENCY_NONE`；
- 单独写 `JS_CONFIG_JOB_CHAIN_FLAG`；
- 直接套 Android PM 0x221000 全窗口差异值；
- 用寄存器 diff 代替状态机移植。

这些试验说明单点值不是根因，但没有完成 vendor 调用链复刻。

## 正确的下一步

停止更多寄存器单点试验，按顺序完整移植：

1. `kbase_pm_update_state` 状态转移（含 power level/core mask 状态）；
2. 它调用的 `3dae0`/`3d2ac`/`3d350`/`3d808` core-state helper；
3. `kbase_pm_ca_get_core_mask` 的 core 选择；
4. job 提交的 `kbase_job_hw_submit` 完整序列；
5. 最后才对照 Panfrost 的 job/power 路径做整体替换/适配。

在此之前不改单个 PM/JS 寄存器值。
TV mainline，p8 stock；目标 active。
