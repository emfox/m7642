# 311 · MI_CAP buffer 的 MMA/MPool 实际分配器

## 1. 证据

`mi_os_AllocateMmaMemory`（mik 0x15bb50）反汇编调用：

```text
MSOS_MMA_buf_tag_check
MsOS_MMA_Sec_Alloc
MsOS_MMA_Alloc
MsOS_MPool_Mapping_v2
MsOS_MMA_free
MI_OS_Pa2CachedVa
```

`mi_os_PutMmaBufFd` / `GetMmaBufFd` 调用：

```text
MsOS_MMA_putfd
MsOS_MMA_getfd
```

`mi_os_AllocateMmaMemory` 还调用 `mi_os_QuerySupportMma`；MMA 是 MStar 的内存分配/映射子系统，帧 buffer 不是 DIP RIU 字段。

## 2. 当前链路

```text
MI_CAP_CaptureOne
  -> MI_OS_AllocateIommuMemory
     -> mi_os_AllocateMmaMemory
        -> MsOS_MMA_Alloc / MsOS_MPool_Mapping_v2
  -> DIP 硬件写入 MMA frame
  -> MI_CAP 返回 physical/结果
```

因此在 DIP RIU 中找不到 buffer 地址是合理的：buffer 地址由 MMA/MPool 管理，DIP 见到的是 MMA/IOMMU 映射。

## 3. 下一步

1. **测试 DIP 物理地址路径**：检查 `HAL_XC_DIP_SetBuffer` 的
   `0x1f667038/03c` 是否可在 mainline 指向 CMA 物理地址（绕过 MMA）；
2. 反汇编 `HAL_XC_DIP_CpatureOneFrame2`、`SetOutputCapture`，补齐 DIP 触发序列；
3. 若 DIP 必须用 MMA/IOMMU，则需要继续移植 `MsOS_MMA/MPool` 或寻找 MStar MMU
   寄存器接口；
4. 继续查 MI_DISP/XC 的 HDMI RX -> VOP 输入路由。

当前 mainline #290，`de=1`；mainline 视频捕获仍未实现。
