# 174 · 更直接的 vendor 同代 kbase 源码参考（bifrost/r15p0）

找到 Amlogic 的 `mali-driver` 镜像，其中 `bifrost/r15p0` 的
`mali_kbase_pm_driver.c` 具有与 vendor 相同的一代 kbase 结构：

```text
kbase_pm_update_state
  -> kbase_pm_l2_update_state
  -> kbase_pm_shaders_update_state
  -> (shaders 关闭时重入 L2 state)
kbase_pm_update_cores_state
  -> kbase_pm_update_cores_state_nolock
     -> desired_shader_bitmap / tiler bitmap
     -> core power 操作
```

参考 URL：

https://android.1.googlesource.com/kernel/amlogic-tv-modules/mali-driver/+/7c6e2c22d0cb0e39e969e39bdc0398a2c2f205d9/bifrost/r15p0/kernel/drivers/gpu/arm/midgard/backend/gpu/mali_kbase_pm_driver.c

该源码只作为流程/结构参照，最终以在板 `mali_kbase.ko` 反汇编确认。由于
当前 web_fetch 对 googlesource 文本抓取持续失败，源码尚未能落到本地；
vendor 二进制侧的 helper 路径已保存在：

```text
analysis/gpu/vendor-kbase-l2-shader-helpers.dis
analysis/gpu/vendor-kbase-pm-callpath.dis
```

下一步：按 r15p0 源码的函数分段，逐个把 vendor 的 `3dbf8`（L2）、
`3d210`（shader）、`3dae0/3d2ac/3d350`（core state）完整移植进 mainline；
在此之前不做寄存器单点写入。

TV mainline，p8 stock；目标 active。
