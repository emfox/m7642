# 236 · 0x1f20104c 候选位测试（失败）

对比 vendor/mainline 0x1f201000 窗口，唯一差异：

```text
vendor   0x1f20104c = 0x3003
mainline 0x1f20104c = 0x2003
```

差异是 bit12。测试在 mainline kbase 镜像上写入：

- 32-bit `devmem 0x1f20104c 0x3003` -> 读回 `0x2004`，bit12 未保留；
- 16-bit `devmem 0x1f20104c 16 0x3003` -> 读回 `0x2`，bit12 未保留；
- 两次 reset IRQ 都失败，仍为：

```text
GPU identified as 0x2 arch 7.4.0 r1p0 status 0
Reset interrupt didn't reach CPU
Late backend initialization failed
```

所以 0x1f20104c 不是可写 GPU IRQ route 位。TV 已恢复 normal mainline
（Panfrost 正常）；Android full-cap su 仍保留在 system。

目标 blocked/paused。
