# 157 · 完整抽出 vendor kbase PM 状态机反汇编

为按 vendor 流程而不是逐个寄存器猜测，已从 `analysis/mali_kbase.ko` 完整
抽出：

```text
analysis/gpu/vendor-kbase-pm.dis  (1196 行)
```

包含完整函数：

```text
kbase_pm_init_hw             0x3ef20
kbase_pm_update_state        0x3e120
kbase_pm_enable_interrupts   0x3eb88
kbase_pm_disable_interrupts  0x3ecc4
mstar_pm_on                  0x342e4
mstar_pm_off                 0x342c8
mstar_pm_resume              0x34320
mstar_pm_suspend             0x34304
init_registers               0x343c0
power_on                     0x34810
power_off                    0x349b0
```

`mstar_pm_on` 只是：

```text
mstar_pm_on -> power_on
mstar_pm_off -> power_off
mstar_pm_resume -> init_registers + power_on
```

它们操作的是 MStar PM/clock（`0x221xxx/0x2c2xxx`），不包含 Mali shader
core 状态机。`kbase_pm_update_state` 才调用：

```text
kbase_hwaccess_pm_resume helpers
kbase_pm_ca_get_core_mask
kbase_pm_enable/disable_interrupts
kbase_reg_write/read
```

下一步应继续展开 `kbase_hwaccess_pm_resume` 及其 `+0x1b0/+0x668/...`
helper，按这条 kbase PM 状态机序列移植/对照；不应再对 MStar `mstar_pm_on`
寄存器做单点修改。

当前 mainline 已按 vendor MStar 序列移植（note 156），结果仍
`SHADER_PWRACTIVE=0`；TV mainline，p8 stock。
