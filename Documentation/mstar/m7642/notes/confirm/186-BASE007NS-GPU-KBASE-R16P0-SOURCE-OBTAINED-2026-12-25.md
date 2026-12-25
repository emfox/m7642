# 186 · r16p0 原版 kbase PM driver 已拿到

代理重启后，通过 7890 + `-k`（googlesource 证书不匹配）成功下载：

```text
analysis/gpu/upstream/mali_kbase_pm_driver_r16.c   (1923 lines)
```

来源：

```text
https://android.1.googlesource.com/kernel/amlogic-tv-modules/mali-driver/+/7c6e2c22d0cb0e39e969e39bdc0398a2c2f205d9/bifrost/r16p0/kernel/drivers/gpu/arm/midgard/backend/gpu/mali_kbase_pm_driver.c?format=TEXT
```

这正是与在板 `mali_kbase.ko` 相同的 r16p0（`K:r16p0-01rel0.584c579e69.20220917(GPL)`）源码。

关键函数：

```text
kbase_pm_update_state          line 986
kbase_pm_l2_update_state       line 436
kbase_pm_shaders_update_state  line 721
```

r16 的 `kbase_pm_update_state`：

```c
if (!kbdev->pm.backend.gpu_powered)
    return;
kbase_pm_l2_update_state(kbdev);
kbase_pm_shaders_update_state(kbdev);
if (prev_shaders_state != OFF_CORESTACK_OFF &&
    shaders_state == OFF_CORESTACK_OFF)
    kbase_pm_l2_update_state(kbdev);
```

因此之前 r18p0 只能作为参考；现在有 r16p0 精确源码，可与 vendor r16p0 二进制逐函数对应，开始完整移植。

TV mainline，p8 stock；目标 active。
