# 269 · bit54 MStar PTE quirk 离线构建完成，待 TV 恢复验证

TV 仍不可达（ping/ADB/SSH/串口无）。

已重新实现正确的 PTE quirk：

```c
IO_PGTABLE_QUIRK_MSTAR_PTE
PTE &= ~(nG | SH_OS | SH_IS)
PTE |= 1 << 54
```

并保留 Panfrost MStar 的 no `IOMMU_CACHE`（AttrIndx=0）。

构建成功：

```text
build_rc=0
image_rc=0
kimage md5 733cbc58207f0d2c5fc040b49c2d424c
built 2026-12-26T00:42:35+08:00
```

尚未在 TV 上 verify（TV 需要手动断电恢复）。

下一步：

1. 手动恢复 TV 到 Android；
2. `ws.sh verify base007ns` 验证 bit54 镜像；
3. 跑 Panfrost null job/GL，观察 normal AArch64 MMU 是否完成；
4. 若仍失败，再分别隔离 SH/nG 与 bit54，不再使用 bit62/页表后处理。
