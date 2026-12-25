# 275 · 只清 nG 的 PTE 变体离线构建完成

TV 在 Round 31 仍未恢复（ping/ADB/SSH/串口无），因此未 verify。

已构建只清 nG、不置 bit54 的单 bit 变体：

```text
IO_PGTABLE_QUIRK_MSTAR_PTE
PTE &= ~ARM_LPAE_PTE_nG
保留 no IOMMU_CACHE
```

构建/镜像成功：

```text
build_rc=0
image_rc=0
image md5 841c72db155f2732f73f956b785cf6db
```

镜像尚未安装到 TV，也没有 verify。

TV 恢复后的顺序：
1. 先 verify 该 nG-only 镜像，测试 job；
2. 若仍失败，再构建/验证只清 SH 的变体；
3. 任何变体 verify 时全程抓串口；bit54 只能最后测试，且需限制到
   `IOMMU_NOEXEC`/数据映射。
