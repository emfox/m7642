# 221 · MALI_DEBUG 构建：修复 getnstimeofday，但 IRQ 仍失败

开启 `MALI_DEBUG` 编译，debug trace 路径遇到 7.4 已删除 API：

```text
mali_kbase_device.c:348: getnstimeofday(&trace_msg->timestamp)
```

改为：

```c
ktime_get_real_ts64(&trace_msg->timestamp);
```

后模块可编译。结果：

- `platform_context` 偏移从 7512 变为 7528（仍不是 vendor 7192）；
- 模块仍没有 `mali_debug_level`/`regs_history`（仅 CFLAGS 加宏不等于
  Kbuild 的 MALI_DEBUG 对象配置）；
- kbase reset IRQ 仍失败。

结论：MALI_DEBUG 配置差不是 reset IRQ 根因；同时它暴露了一个明确的
7.4 API 适配缺口（getnstimeofday 已移除）。

TV 已恢复正常 mainline，Panfrost/DRM 正常。目标 active。
