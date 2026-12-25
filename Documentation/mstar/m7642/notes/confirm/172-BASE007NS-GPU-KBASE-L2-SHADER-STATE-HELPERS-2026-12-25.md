# 172 · vendor kbase L2/shader state helper 的真实寄存器路径

按 `kbase_pm_update_state` 的调用顺序：

```text
kbase_pm_update_state
  -> 3dbf8   (L2 state helper, 对应 upstream kbase_pm_l2_update_state)
       -> 3dae0(core state update)
            3d2ac(w1=0x110, w3=0x40/0x80) -> 0x150/0x190
            3d2ac(w1=0x120, w3=0x80/0xC0) -> 0x1A0/0x1E0
  -> 3d210   (shader state helper)
       -> 3dae0(core state update)
```

具体看到 `3dbf8` 调用：

```text
3d350(0x120, 0x100)
3d350(0x120, 0x40)
3d350(0x110, 0x100)
3d350(0x110, 0x40)
3dae0(0x120, 0xC0)
3dae0(0x110, 0x80)
3dae0(0x120, 0x80)
```

说明 vendor 的 core power 并不是 Panfrost 的 `SHADER_PWRON=0x180` 一处；
而是 `0x110/0x120` group + `0x40/0x80/0xC0` 的组合，落到
`0x150/0x190/0x1A0/0x1E0` 等状态寄存器。Panfrost 只写
`0x180/0x190/0x1A0`，并没有实现这条完整状态机，这正是之前单点试验无效的
原因之一。

完整反汇编：

```text
analysis/gpu/vendor-kbase-l2-shader-helpers.dis
analysis/gpu/vendor-kbase-pm-callpath.dis
```

下一步：按 `3dbf8`（L2 state）→ `3d210`（shader state）的顺序，把
`3dae0` 的 group/mask 写入完整实现到 mainline，而不是继续写单个
0xE00/0xE10 或 SHADER_PWRON 值。

TV mainline，p8 stock；目标 active。
