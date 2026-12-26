# 309 · MI_CAP buffer 由 MI_SYS/IOMMU 管理（不在 DIP RIU）

## 1. 证据

`mik.ko` 内部包含完整 MI_SYS/IOMMU 相关函数：

```text
MI_SYS_AllocateMmapLayout      0x1ffc38
MI_SYS_FreeMmapLayout          0x2007e8
MI_SYS_MappingMmapLayout       0x1ff9b0
MI_OS_AllocateIommuMemory      0x15a5f0
MI_OS_FreeIommuMemory          0x15a700
MI_OS_IommuOperation           0x157200
MI_OS_Pa2CachedVa              0x154d9c
MI_OS_Pa2NonCachedVa           0x154e08
```

`MI_CAP_CaptureOne` 的反汇编中确实出现：

```text
MI_SYS_FreeMmapLayout
MI_OS_FreeIommuMemory
MI_OS_AllocateIommuMemory
```

`MI_CAP_ProcessBufDone` 也会释放 IOMMU 映射。这说明 MI_CAP 的帧缓冲生命周期
由 **MI_SYS/IOMMU** 管理；DIP RIU 里没有 buffer 地址字段与此一致。

## 2. 已排除的 DIP RIU 窗口

在已抓取的 MI_CAP idle/active 窗口：

```text
0x1f067000  无差异
0x1f133000  无差异
0x1f242000  7 个控制位变化
0x1f266000  9 个控制位变化
0x1f267000  部分控制/状态变化（0x1f267c.. / 0x1f267d..）
0x1f607000  无差异
0x1f667000  无差异
```

没有出现 32-bit buffer 物理地址或大规模地址变化。

## 3. 下一步

1. 反汇编 `MI_OS_IommuOperation`、`MI_OS_AllocateIommuMemory`、
   `MI_SYS_AllocateMmapLayout`，定位 IOMMU/MMU 的寄存器窗口和页表格式；
2. 抓取 Android MI_CAP active/idle 的 IOMMU/MMU 窗口差异，确定实际 buffer 映射；
3. 评估 mainline 是否可复用/移植 MStar MMU/IOMMU 逻辑；必要时用 mainline CMA 物理
   内存配合 DIP 的物理地址路径（如果 DIP 支持）；
4. 同时继续查 `MI_DISP`/XC 的 HDMI 输入路由。

当前 mainline #290，`de=1`；mainline 视频捕获仍未实现。
