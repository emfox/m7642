# 161 · vendor kbase PM 完整调用链补齐

新增完整反汇编：

```text
analysis/gpu/vendor-kbase-pm-callpath.dis
```

包含：

```text
kbase_pm_clock_on
kbase_pm_do_poweron
kbase_pm_do_poweroff
kbase_pm_update_active
kbase_pm_update_cores_state
kbase_pm_update_cores_state_nolock
kbase_pm_ca_get_core_mask
```

调用链：

```text
kbase_pm_update_active
  -> kbase_pm_do_poweron / kbase_pm_do_poweroff
kbase_pm_do_poweron
  -> kbase_pm_clock_on
       -> 平台回调 mstar_pm_on
       -> kbase_pm_init_hw（首次）
       -> kbase_pm_enable_interrupts
       -> kbase_pm_update_state
  -> kbase_pm_update_cores_state
```

结论与矛盾点：

- vendor `kbase_pm` 本身没有显式 `SHADER_PWRON` 写；
- 平台 `mstar_pm_on/off` 是 GPU 时钟/电源的唯一显式回调；
- 但 note 160 的实验证明跳过 Panfrost PWRON 会直接
  `JOB_POWER_FAULT`，说明 core power 还有一条我们未定位的写入路径；
- 下一步应从 `kbase_pm_update_state` 调用的：
  - `kbase_hwaccess_pm_resume+0x1b0`
  - `kbase_hwaccess_pm_resume+0x70`
  - `kbase_hwaccess_pm_resume+0x940`
  - `kbase_pm_ca_get_core_mask`
  这些 helper/状态位继续展开，确认哪个 helper 真正把 shader core 电源打开。

TV 当前 mainline 候选、p8 stock；目标 active。
