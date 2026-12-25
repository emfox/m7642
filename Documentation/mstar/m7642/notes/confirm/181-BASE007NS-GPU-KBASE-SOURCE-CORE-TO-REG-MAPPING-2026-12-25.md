# 181 · r18p0 源码确认 vendor 3dae0= kbase_pm_invoke，PWRON 映射

已落地的完整 Bifrost kbase 源码：

```text
analysis/gpu/upstream/mali_kbase_pm_driver_bifrost.c
```

源码中的映射：

```c
ACTION_PWRON = SHADER_PWRON_LO - SHADER_PRESENT_LO  // 0x80
ACTION_READY = SHADER_READY_LO - SHADER_PRESENT_LO  // 0x40
ACTION_PWRTRANS = SHADER_PWRTRANS_LO - SHADER_PRESENT_LO // 0xC0
```

`core_type_to_reg(core_type, action)` 返回 `core_type + action`：

```text
shader 0x100 + PWRON 0x80 -> 0x180
tiler  0x110 + PWRON 0x80 -> 0x190
L2     0x120 + PWRON 0x80 -> 0x1A0
L2     0x120 + PWRTRANS 0xC0 -> 0x1E0
```

`kbase_pm_invoke()` 就是写这些寄存器（lo/hi），`kbase_pm_get_state()` 通过
`core_type_to_reg` 读取 READY/TRANS/ACTIVE。

因此：

- vendor `3dae0` 对应 `kbase_pm_invoke`；
- vendor `3d2ac` 对应 `core_type_to_reg`；
- vendor `3d350` 对应 `kbase_pm_get_state`；
- Panfrost 的 `SHADER_PWRON=0x180`、`TILER_PWRON=0x190`、
  `L2_PWRON=0x1A0` 地址本身是对的；
- 缺口不是漏写 PWRON 地址，而是完整 `kbase_pm_update_state` 的
  desired/ready/trans 状态机没有实现。

下一步按 `kbase_pm_shaders_update_state` / `kbase_pm_l2_update_state`
逐状态实现，而不是继续对寄存器单点写值。

TV mainline，p8 stock；目标 active。
