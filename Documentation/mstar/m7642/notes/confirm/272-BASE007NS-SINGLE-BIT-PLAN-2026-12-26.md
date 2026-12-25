# 272 · bit54 quirk 的下一步单 bit 矩阵

TV 在本轮仍不可达（ping/ADB/SSH/串口无）。当前源码已回退到 clean 无 cache 基线，
并重新 build/image。

## 已知结论

1. `panfrost_open()` 创建 MMU；`io_pgtable` 的 S1 允许掩码不包含自定义
   `IO_PGTABLE_QUIRK_MSTAR_PTE` 时，open 返回 `EINVAL`。补上允许掩码后 quirk
   才实际生效。
2. quirk 同时执行：
   - 清 nG
   - 清 SH
   - 置 bit54
   - 并叠加 no-IOMMU_CACHE 的 AttrIndx=0
   后，TV 在 verify 后进入 U-Boot `Power Down`，无法区分哪个位导致。
3. vendor AS1 的 JS job 数据 leaf PTE 是：
   `0x40000055ff0443`，AttrIndx0/SH0/nG0/bit54=1。
   但该样本是 job 数据页，不一定是 shader 可执行页，bit54 对 shader 的适用性
   尚未确认。
4. 之前错误 bit62 不是唯一变量；现在必须单 bit 隔离。

## 恢复后的测试顺序

每次只保留一个变化并抓串口：

| 变体 | AttrIndx | SH | nG | bit54 |
|---|---|---|---|---|
| clean | 1 | 3 | 1 | 0 |
| no-cache | 0 | 2 | 1 | 0 |
| +bit54 | 0 | 2 | 1 | 1 |
| +clear-nG | 0 | 2 | 0 | 1 |
| +clear-SH | 0 | 0 | 0 | 1 |

另外需要检查 `prot & IOMMU_NOEXEC`：bit54（XN）不应无条件作用于可执行
shader 映射；vendor 的 bit54 样本是 job 数据页，不能直接外推到所有 PTE。

TV 当前不可达，需要用户手动恢复 Android 后再验证。
