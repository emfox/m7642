# 266 · MStar PTE quirk（SH/nG/bit62）导致不可达，撤销

## 实验

在 `io_pgtable` 增加：
`IO_PGTABLE_QUIRK_MSTAR_PTE`，对 Panfrost MStar AS 的所有 stage-1 PTE：
- 清 `ARM_LPAE_PTE_nG`
- 清 `ARM_LPAE_PTE_SH_OS/SH_IS`
- 置 PTE bit62

目标是把 Panfrost leaf PTE 从
`AttrIndx0, SH2, nG1, bit62=0`
改成 vendor 的
`AttrIndx0, SH0, nG0, bit62=1`。

结果：mainline 启动后 SSH/ADB 不可达，多次 powercycle/IR 后 TV 仍无网络/串口；
说明该 quirk 或这些位会导致启动/GPU 路径挂死，不能保留。

## 已撤销

- 移除 `IO_PGTABLE_QUIRK_MSTAR_PTE` 定义、PTE 修改、Panfrost 启用；
- 保留已验证可启动的 clean 无 `IOMMU_CACHE` 路径；
- 已重新 build/image clean 镜像（未能在 TV 上 verify，因 TV 当前离线/不可达）。

## 当前状态

- identity AS + JS_HEAD=PA 可让 job 5ms 完成（已确认）；
- vendor/Panfrost PTE 差异已定位为 SH/nG/bit62；
- 通过 `io_pgtable` 直接改这些位会挂死 TV，需改用更隔离的单 bit 实验
  （串口可观察）+ 先恢复 TV；
- TV 需手动断电重启或恢复 Android，当前无 ping/ADB/SSH/serial。

Android full-cap su 保留；目标继续。
