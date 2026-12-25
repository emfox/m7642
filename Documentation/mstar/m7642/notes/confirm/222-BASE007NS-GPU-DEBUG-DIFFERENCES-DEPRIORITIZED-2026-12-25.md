# 222 · debug 配置差异暂不追（用户决定）

用户决定：`MALI_DEBUG`/debugfs 可以不一致，应该不影响功能，不再投入。

本轮只做回退和恢复：

- `base007ns-kbase` 的 `CONFIG_DEBUG_FS` 从临时 y 回退为 n；
- 按 DEBUG_FS=n 重建 kbase workspace；
- 普通 `mali_kbase.ko` 重建成功（658,400 B）。

过程中额外记录到的非功能项（不追）：

```text
CONFIG_DEBUG_FS=y 会编入 mali_kbase_debug_mem_view.c
7.4 get_file_rcu(struct file **) 与 vendor 4.9 调用形式不同
```

下一步只查功能性差异：GPU power state、GPU IRQ 输出本身；
不再把 MALI_DEBUG/debugfs 当作 IRQ 根因。

TV 当前正常 mainline，Panfrost/DRM 正常。目标 active。
