# 358 · DIP 可能依赖 MPool/IOMMU 映射；直接 CMA 物理地址无效

## 1. mainline 检查

搜索 mainline `drivers/gpu/drm`、`drivers/misc`、`drivers/iommu` 中的
`MStar DIP`、`MPool`、`MMA` 相关实现：没有 MStar DIP/MPool/MMA 驱动。
仅有通用 IOMMU 框架。

`dmesg`：

```text
iommu: Default domain type: Translated
iommu: DMA domain TLB invalidation policy: strict mode
```

`/sys/class/iommu` 为空，`/proc/iommu` 不存在。mainline 当前没有为
MStar DIP 建立 IOMMU/MPool 映射。

## 2. 与 MI_CAP 的关系

Android MI_CAP 依赖：

- `MI_SYS_AllocateMmapLayout`；
- `MI_OS_AllocateIommuMemory`；
- `MI_OS_IommuOperation`；
- `MI_OS_AllocateMmaMemory`；
- MPool `PA2BA/BA2PA/Mapping`。

DIP 的窗口/捕获目标很可能通过 MPool/IOMMU 得到总线地址，而不是直接
使用 CMA 的物理地址。此前 mainline 的 CMA 测试只尝试了：

```text
0x1f667038/3c/98/9c
0x1f266c40/44 等候选
```

都无帧。结合 `HAL_XC_DIP_SetBuffer` 不在 MI_CAP 的 ftrace 调用链、
`0x1f667038` 在 Android idle/active 均为 0，当前证据指向：

```text
DIP 捕获目标很可能需要 MPool/IOMMU 映射，
不能直接写 CMA 物理地址。
```

## 3. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA `0x9c100000`，`nz32=0`；
- mainline 缺少 DIP 输出的 MPool/IOMMU 映射；
- 无 DIP 帧。

## 4. 后续方向

1. 从 Android 的 `MI_OS_AllocateIommuMemory` / `MPool_Mapping` 路径
   反推 DIP 捕获 buffer 的 BA/IOVA 及写点；
2. 在 mainline 实现最小 MPool/IOMMU 映射（或让 DIP 使用直接 PA 模式，
   如果硬件支持）；
3. 才能把 `0x9c100000` 的 CMA 缓冲区映射给 DIP 并继续捕获验证。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
