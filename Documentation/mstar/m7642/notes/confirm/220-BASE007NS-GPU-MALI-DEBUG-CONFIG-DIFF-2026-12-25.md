# 220 · MALI_DEBUG 配置与 vendor 不同

`strings` 对比：

```text
vendor mali_kbase.ko:
  mali_debug_level
  regs_history_enabled
  regs_history_size
  Couldn't create mali debugfs...

当前 mali_kbase.ko:
  没有 mali_debug_level / regs_history
```

当前 kernel config 中没有 `CONFIG_MALI_DEBUG`；Kconfig 中该选项存在：

```text
analysis/gpu/kbase-r16-port/Kconfig:109: config MALI_DEBUG
```

所以 vendor 是 `MALI_DEBUG` 构建，当前不是。这也是除 7.4 API 适配层外
的明确差异：

```text
当前 platform_context offset = 7512
vendor kbdev+7192          = 7192
```

下一步如果要继续追求“与 vendor 一致”，需要：

1. 在 kbase workspace 打开 `CONFIG_MALI_DEBUG`（vendor 显然是打开的）；
2. 重新确认 `struct kbase_device` 偏移变化；
3. 再对比 `platform_context` 和 vendor `kbdev+7192` 是否落到同一字段。

TV 当前正常 mainline，Panfrost/DRM 正常。目标 active。
