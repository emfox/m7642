# 312 · MMA/MPool 实现在 utpa2k（Android kallsyms 确认）

## 1. kallsyms 证据

Android `/proc/kallsyms`（kptr_restrict=0）中与 MMA/MPool 相关的符号全部位于
`[utpa2k]`，例如：

```text
MsOS_MMA_Alloc / free / Sec_Alloc / getfd / putfd / map / flush
MsOS_MPool_Init / Close / Mapping / Mapping_v2 / UnMapping
MsOS_MPool_PA2BA / BA2PA / VA2PA / PA2KSEG0 / PA2KSEG1
MsOS_MMA_Init / Exit / Pipeid_Alloc ...
```

这确认了以下路径：

```text
MI_CAP -> MI_OS -> mi_os_AllocateMmaMemory -> MsOS_MMA_Alloc
       -> MsOS_MPool_Mapping_v2
```

MMA/MPool 都在 `utpa2k` 中实现，不在 kernel 源码里，也没有独立可移植的源码模块。

## 2. 当前阻塞/待验证点

- MI_CAP 的帧 buffer 依赖 `MsOS_MMA`/`MsOS_MPool` 分配的物理/映射地址；
- `MsOS_MPool_*` 具备 `PA2BA`、`BA2PA`、`VA2PA`、`PA2KSEG` 等物理/总线地址转换
  接口，说明它包含 MStar 的地址映射逻辑；
- mainline 需要做到以下二者之一：
  1. 让 DIP 使用普通物理 CMA 地址（通过 `HAL_XC_DIP_SetBuffer` 的
     `0x1f667038/03c`），绕过 MMA/IOMMU；
  2. 或者移植/重写 `MsOS_MPool`/MMA 的物理映射逻辑。

## 3. 下一步

1. 反汇编 `HAL_XC_DIP` 的 `SetBuffer`/`SetOutputCapture`/`CpatureOneFrame2`，
   验证 DIPR 是否能接受物理地址；
2. 在 Android 上做 `MApi_XC_DIP` 直接调用实验（带物理 buffer），确认是否无需
   MMA/IOMMU；
3. 继续查 MI_DISP/XC 的 HDMI 输入路由；
4. 若只能用 MMA/MPool，则评估从 utpa2k 提取 `MsOS_MPool` 的 PA/BA 映射子集。

当前 TV 已恢复 mainline #290，`de=1`；mainline 视频捕获仍未实现。
