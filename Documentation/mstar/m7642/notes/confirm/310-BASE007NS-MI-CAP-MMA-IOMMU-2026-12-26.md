# 310 · MI_CAP buffer 的 MMA/IOMMU 路径

## 1. 反汇编证据

`MI_OS_IommuOperation`（mik 0x157200）内部：

```text
mi_os_PutMmaBufFd
mi_os_GetMmaBufFd
```

`MI_OS_AllocateIommuMemory`（0x15a5f0）调用：

```text
mi_os_AllocateMmaMemory  (0x15bb50)
```

`MI_SYS_AllocateMmapLayout`（0x1ffc38）使用：

```text
mi_sys_GetMmapLayout
MI_SYS_SetDebugLevel+0x128 等内部布局函数
```

结合 MI_CAP_CaptureOne 的调用：

```text
MI_SYS_FreeMmapLayout
MI_OS_FreeIommuMemory
MI_OS_AllocateIommuMemory
```

结论：MI_CAP 帧 buffer 是 **MMA/IOMMU** 分配的，DIP RIU 窗口只保存控制/状态位，不保存最终 buffer 地址。

## 2. 当前已知 DIP RIU 地址

```text
0x1f261f5c  DIP output capture control bit11
0x1f266c04  source scan type bit15
0x1f267604  source scan type bit15
0x1f267804  source scan type bit15
0x1f667038/03c / 098/09c  HAL_XC_DIP_SetBuffer 候选 (MI_CAP 未使用)
```

MI_CAP idle/active 下这些窗口没有出现 buffer 地址。

## 3. 下一步

1. 反汇编 `mi_os_AllocateMmaMemory` / `mi_os_PutMmaBufFd` /
   `mi_os_GetMmaBufFd`，确定 MMA 的物理地址分配与 IOMMU 映射关系；
2. 检查 DIP 是否可以接受 **物理地址**（绕过 IOMMU）：
   - 若可以，mainline 用 CMA 物理地址 + DIP SetBuffer 即可；
   - 若必须 IOMMU，则需移植/实现 MStar MMA/IOMMU；
3. 继续抓 MI_DISP/XC 输入源路由；
4. 定位后才编写 mainline DIP 最小捕获模块。

当前 mainline #290，`de=1`；mainline 视频捕获仍未实现。
