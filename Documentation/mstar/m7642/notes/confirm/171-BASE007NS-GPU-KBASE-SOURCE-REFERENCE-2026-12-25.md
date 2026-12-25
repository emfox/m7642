# 171 · kbase PM 状态机的上游参考源

为了按完整调用链移植，找到同结构的 ARM kbase 源码作为流程参考（最终仍以
在板 vendor 二进制为准）：

- `kernel/google-modules/gpu/mali_kbase/backend/gpu/mali_kbase_pm_driver.c`
  - `kbase_pm_update_state()` 先调用 `kbase_pm_l2_update_state()`，再调用
    `kbase_pm_shaders_update_state()`；shader 关闭时再重入 L2 state；
  - `kbase_pm_update_cores_state()` / `kbase_pm_update_cores_state_nolock()`
    使用 desired_shader_bitmap / tiler bitmap，并调用 core power 操作；
- 旧 r15/r21 source 也有 `kbase_pm_update_cores_state_nolock()` 和
  `kbase_pm_ca_get_core_mask()`。

参考 URL：

```text
https://android.googlesource.com/kernel/google-modules/gpu/+/7123ec013f3ce88dcecebe32494c0631cfd9bc6d/mali_kbase/backend/gpu/mali_kbase_pm_driver.c
https://android.googlesource.com/kernel/arm64/+/f14d865f98664559f21c2729d582c752e78edfc9%5E%21/drivers/gpu/arm/midgard/backend/gpu
https://nest-open-source.googlesource.com/manifest_repos/mali-driver/+/0bde759bc5682bba7de558e308410bbc6d08d2d8%5E%21/mifrost...
```

## 映射到 vendor helper

没有 `SHADER_PWRON` 的直接写并不等于 core power 不存在；vendor binary 的
`kbase_pm_update_state` 调用的 `3dae0`/`3d2ac`/`3d350` 等 helper 对应
L2/shader core 状态机的底层寄存器操作。只写 `0xE00/0xE10` 显然只是局部。

## 下一步

停止寄存器单点对齐。按 source 的分段顺序，将：

```text
kbase_pm_update_state
  -> kbase_pm_l2_update_state
  -> kbase_pm_shaders_update_state
  -> kbase_pm_update_cores_state
  -> kbase_pm_update_cores_state_nolock
```

逐段映射到 vendor binary 的 helper，再实现到 Panfrost。

TV mainline，p8 stock；目标 active。
