# 218 · 编译期证明：当前 platform_context 不在 vendor kbdev+7192

在 `platform/mstar` 加编译期断言：

```c
static_assert(offsetof(struct kbase_device, platform_context) == 7192,
              "platform_context offset must match vendor 7192");
```

编译失败：

```text
error: static assertion failed:
"platform_context offset must match vendor 7192"
```

说明 vendor `mstar_platform_init` 里的：

```text
str x1, [x21, #7192]   ; kbdev + 7192 = mstar_pm_base
```

并不是当前 7.4 构建的 `struct kbase_device.platform_context` 偏移。此前
把 `platform_context` 当作 vendor `kbdev+7192` 字段的假设是错的。

因此当前 kbase 源码与在板二进制**没有完全一致**，而且差异不只是 7.4 API
适配层，还包括：

- 结构体字段布局/config 差异导致 `kbdev+7192` 字段未识别；
- `get_dram_length` 的 vendor 全局存储未逐项对齐；
- `platform_power_down_only` 等 vendor 全局状态未确认；
- kbase 主体仍有 mmap/shrinker 等 7.4 stub。

另：前一轮读 GICD_ISPENDR2 = 0，hwirq85 无 pending，说明 GPU 侧仍未拉 IRQ。

断言已移除以恢复构建；TV 已恢复正常 mainline，Panfrost/DRM 正常。
目标 active。
