# 206 · kbase vendor MStar platform 函数逐一对齐，IRQ 仍失败

不再用 clk refcount 的 `clk_prepare_enable` 语义，改为从
`drivers/clk/mstar/clk-m7642-gpu.c` 导出 vendor 等价函数：

```text
mstar_gpu_pm_init          -> init_registers
mstar_gpu_pm_power_on      -> power_on
mstar_gpu_pm_power_off     -> power_off
mstar_gpu_pm_resume        -> init_registers + power_on
mstar_gpu_pm_get_dram_length -> vendor get_dram_length
```

`platform/mstar` 改为直接调用：

```text
mstar_platform_init -> mstar_gpu_pm_init + get_dram_length
mstar_pm_on         -> mstar_gpu_pm_power_on，返回 1
mstar_pm_off        -> mstar_gpu_pm_power_off
mstar_pm_resume     -> mstar_gpu_pm_resume
mstar_pm_suspend    -> mstar_gpu_pm_power_off
mstar_platform_term -> 空
```

同时按 vendor 反汇编：

- `power_on` 只保留 5 组寄存器操作；
- 不再每次写 11 个 Android PM 状态值；
- 不再用 clk refcount 跳过 power 序列；
- `mstar_gpu_pm_get_dram_length` 按 vendor 读取
  `0x2025a4`/`0x200da4` 的 nibble 计算 DRAM length。

构建和加载仍成功走到：

```text
GPU identified as 0x2 arch 7.4.0 r1p0 status 0
Reset interrupt didn't reach CPU
Late backend initialization failed
probe failed with error -22
```

因此已确认 vendor platform 函数对齐后仍无 reset IRQ；问题在 MStar IRQ route
或 kbase 平台字段之外的驱动状态。下一步应查 MStar IRQ route/PM 寄存器与 vendor
Android 的差异，而不是继续改 kbase platform。

TV 已恢复 normal base007ns，Panfrost/DRM 正常。目标 active。
