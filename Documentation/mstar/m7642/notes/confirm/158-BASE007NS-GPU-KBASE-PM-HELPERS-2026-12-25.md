# 158 · vendor kbase PM helper 序列：shader 上电仍由 MStar 平台回调控制

从 `analysis/mali_kbase.ko` 继续展开：

```text
kbase_pm_do_poweron
  -> kbase_pm_clock_on
       -> 平台回调 [x19+672] = mstar_pm_on
       -> kbase_pm_init_hw（首次上电）
       -> kbase_pm_enable_interrupts
       -> kbase_pm_update_state
  -> kbase_pm_update_cores_state
```

`kbase_pm_clock_on` 的平台回调是 `mstar_pm_on`，而 `mstar_pm_on` 只
调用 MStar `power_on`（MStar PM 寄存器写序列）。vendor kbase 自身在
`kbase_pm_update_state`/helpers 中未发现写 `SHADER_PWRON`（0x180）的
指令；helper 只看到：

```text
kbase_reg_write(0x30, ...)   # GPU_CMD，值为 5/9 等
```

以及状态位/唤醒。也就是说：

- GPU shader/clock 上电仍由 MStar 平台 `mstar_pm_on` 控制；
- mainline 已按 vendor `mstar_pm_on/init_registers/power_on` 完整序列
  移植（note 156）；
- 但 `SHADER_PWRACTIVE` 仍为 0。

因此问题不是“漏了 kbase 里的一个 SHADER_PWRON 写”；需要继续确认：

1. mainline 的 `mstar_gpu_power_on` 是否实际到达了与 vendor 相同的
   MStar PM 最终值（不是单点猜测，而是完整序列后的整组状态）；
2. `mstar_pm_on` 的调用时机/返回值是否和 kbase 的 clock_on 状态一致；
3. `SHADER_PWRACTIVE=0` 是否只是当前 job 未真正进入 shader 的结果，而不是
   电源状态本身（需要同时看 GPU_STATUS/JS 状态）。

已保存 vendor helper 反汇编：
`analysis/gpu/vendor-kbase-pm-helpers.dis`。
