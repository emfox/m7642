# 271 · bit54 quirk 允许掩码修复后首次真正生效，TV 启动失败

## 本轮过程

TV 在用户手动恢复后回到 Android，`ws.sh verify base007ns` 启动 bit54 镜像
（#230）成功；但 Panfrost `open(/dev/dri/renderD129)` 返回 `EINVAL`。

定位：`panfrost_open()` 会创建 MMU，`io_pgtable` 的
`arm_64_lpae_alloc_pgtable_s1()` 不认识 `IO_PGTABLE_QUIRK_MSTAR_PTE`，
允许 quirk 掩码漏了新 bit，导致 `alloc_io_pgtable_ops()` 返回 NULL，
`panfrost_open` 返回 `-EINVAL`。

把 `IO_PGTABLE_QUIRK_MSTAR_PTE` 加入 S1 允许掩码后：

```text
build_rc=0
image_rc=0
verify_rc=124
SSH: No route to host
```

TV 再次只剩 U-Boot -> `Power Down`，串口 1846 字节后消失。说明 quirk 首次
真正作用于 PTE（清 SH/nG、置 bit54、no-cache AttrIndx=0）后，TV 启动路径
不再可用。此前 round27 #230 能启动，只是因为 open 时 quirk 被拒绝、实际
没有生效。

## 结论与回退

- bit54 属性组合（bit54 + 清 SH/nG）不能直接用于当前启动路径；
- 之前错误 bit62 不是唯一变量，现在需要分别隔离：
  - 仅 bit54；
  - 仅清 nG；
  - 仅清 SH；
  - 以及 no-cache 路径；
- 所有 quirk/允许掩码已从源码撤销，保留 clean 无 cache 基线；
- round27 已重新 build/image clean 镜像（TV 不可达未 verify）。

TV 当前再次不可达，需要用户手动断电/恢复 Android；恢复后再做单 bit 隔离。
