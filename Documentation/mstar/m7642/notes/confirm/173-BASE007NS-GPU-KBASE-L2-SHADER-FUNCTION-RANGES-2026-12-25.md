# 173 · vendor kbase L2/shader helper 函数范围确认

`kbase_pm_update_state` 的两个核心 helper 完整范围已固定在：

```text
analysis/gpu/vendor-kbase-l2-shader-helpers.dis
```

其中：

```text
3dbf8  : L2 state helper（先于 shader，内部调用 3dae0/3d350）
3d210  : shader state helper
3d9c4  : queue work（L2 状态机）
3da28  : 另一核心状态操作/CB
3dae0  : core-state 更新（group/mask -> 0x110/0x120 + 0x40/0x80/0xC0）
3d2ac  : group register map
3d350  : 读 64-bit core state
```

这仍是 vendor kbase PM 状态机的静态映射，不是 mainline 完整移植完成。
下一步必须按：

```text
kbase_pm_update_state
  -> 3dbf8 (L2)
  -> 3d210 (shader)
  -> 3dae0/3d2ac/3d350
  -> 3d808/3d9c4/3da28
```

完整实现，不能只写单个 0xE00/0xE10、0x180、0x190、0x1A0、0x1E0 值。

TV mainline，p8 stock；目标 active。
