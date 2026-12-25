# 175 · kbase PM 状态机源码副本与当前缺口

找到的公开源码副本（用于完整状态机移植参照）：

- Amlogic mali-driver，bifrost/r15p0：
  https://android.1.googlesource.com/kernel/amlogic-tv-modules/mali-driver/+/7c6e2c22d0cb0e39e969e39bdc0398a2c2f205d9/bifrost/r15p0/kernel/drivers/gpu/arm/midgard/backend/gpu/mali_kbase_pm_driver.c
- Google modules/gpu 新版：
  https://android.googlesource.com/kernel/google-modules/gpu/+/7123ec013f3ce88dcecebe32494c0631cfd9bc6d/mali_kbase/backend/gpu/mali_kbase_pm_driver.c
- rockchip-linux/kernel 中也有
  drivers/gpu/arm/bifrost_for_linux/backend/gpu/mali_kbase_pm_driver.c 等副本。

当前 web_fetch 对这些 googlesource 文本请求持续失败，源码尚未能落到本地。vendor
二进制侧的完整 helper 反汇编仍是权威对照：

```text
analysis/gpu/vendor-kbase-l2-shader-helpers.dis
analysis/gpu/vendor-kbase-pm-callpath.dis
```

当前缺口仍为：

```text
kbase_pm_update_state
  -> kbase_pm_l2_update_state (vendor 3dbf8)
  -> kbase_pm_shaders_update_state (vendor 3d210)
  -> kbase_pm_update_cores_state / _nolock
  -> 3dae0/3d2ac/3d350 core-state helpers
```

这些尚未完整移植到 mainline；本轮没有再进行寄存器单点写入。
TV mainline，p8 stock；目标 active。
