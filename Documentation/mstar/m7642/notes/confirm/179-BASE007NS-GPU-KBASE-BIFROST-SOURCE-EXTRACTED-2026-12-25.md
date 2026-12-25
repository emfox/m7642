# 179 · 完整 Bifrost kbase PM driver 源码已落地

从 OpenHarmony/Gitee `kernel_linux_patches` 稀疏 clone 后，从
`linux-5.10/rk3568_patch/kernel.patch` 提取出完整：

```text
analysis/gpu/upstream/mali_kbase_pm_driver_bifrost.c   (3417 lines)
```

关键函数：

```text
kbase_pm_update_state             (line ~2118)
kbase_pm_l2_update_state          (line ~1232)
kbase_pm_shaders_update_state     (line ~1679)
kbase_pm_clock_on / init_hw / enable_interrupts 等
```

源码确认：

```text
kbase_pm_update_state:
  if (!gpu_ready) return;
  if (kbase_pm_l2_update_state(kbdev)) return;
  if (kbase_pm_shaders_update_state(kbdev)) return;
  if (shaders just turned off) re-enter L2 state;
  ...
```

这与 vendor binary 的调用顺序一致：

```text
3dbf8  -> kbase_pm_l2_update_state
3d210  -> kbase_pm_shaders_update_state
```

`kbase_pm_shaders_update_state` 在 `KBASE_SHADERS_OFF_CORESTACK_OFF` 状态下，
只有 `shaders_desired` 且 L2 已 ON 时，才调用 `kbase_pm_invoke(..., ACTION_PWRON)`
并把状态推进到 `OFF_CORESTACK_PEND_ON`。

下一步应继续读此源码中的：

```text
kbase_pm_l2_update_state
kbase_pm_shaders_update_state
kbase_pm_invoke / core_type_to_reg
```

并逐函数对应 vendor 的 `3dae0`/`3d2ac`/`3d350`，按完整状态机实现到 mainline。
不再做寄存器单点写入。

TV mainline，p8 stock；目标 active。
