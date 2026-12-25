# 163 · 按调用链发现 vendor kbase 的 0xE00/0xE40 core-power 寄存器

不再跳着找 0x180，按 `kbase_pm_update_state` 的调用链展开到 helper：

```text
kbase_pm_update_state
  -> 3dae0 (core power/state helper)
       -> 3d2ac (core-group register map)
       -> 3d350 (读 core 64-bit state)
       -> kbase_reg_write (写 core state)
```

`3d2ac` 映射：

```text
w1=0x000 -> 0xE00
w1=0x040 -> 0xE10
w1=0x080 -> 0xE20
w1=0x0C0 -> 0xE30
w1=0x100 -> 0xE40
```

`3dae0` 会读写 `0xE00/0xE10/0xE20/0xE30/0xE40` 及 `+4` 的 64 位
core power state。当前 mainline Panfrost 只写 `0x180`
(`SHADER_PWRON_LO`)，完全没有这组 `0xE00` core-power 操作。

这是按 vendor 调用链找到的第一个 mainline 未覆盖的真实 core-power
路径，可能就是 shader core 未真正 active 的原因。下一步：

1. 读取 Android/mainline 的 `0x1f340e00..e44`；
2. 对照 `3dae0` 的 mask/写入值；
3. 把该 helper 的 core-power 状态写入按 vendor 顺序移植进 Panfrost。

完整体反汇编：
`analysis/gpu/vendor-kbase-pm-helper2.dis` / `analysis/gpu/vendor-kbase-pm-callpath.dis`。
TV 当前 Android（ADB 暂时不可达）；目标 active。
