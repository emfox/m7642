# 308 · DIP 0x1f133000 与 0x1f667000 均无 active 差异

## 1. 本轮抓取

Android + HDMI3，MI_CAP idle/active 读取：

```text
0x1f133000 (0x2000)  idle/active
0x1f667000 (0x2000)  idle/active
```

每块 27704B 文本、2048 个 32-bit 值。stream 仍正常：

```text
Capture opened: cap=0x21000003 display=0x36000000
Stream finished: stopped
```

## 2. 结果

- `0x1f667000`（`HAL_XC_DIP_SetBuffer` 的候选 buffer 地址窗口：
  0x1f667038/03c/098/09c）idle/active 0 个差异，候选寄存器均为 0；
- `0x1f133000`（`SetDIPRProperty` 的 0x133xxx 写点）idle/active 0 个差异；
- 此前 `0x1f266000` 有 9 个控制位变化、`0x1f242000` 有 7 个控制位变化；
  `0x1f067000`/`0x1f607000` 无变化。

因此到目前所有 DIP 相关 RIU 窗口中都没有出现明显的 buffer 物理地址。

## 3. 推导与下一步

MI_CAP 的帧缓冲由 `MI_SYS`/IOMMU 管理；`MI_CAP_CaptureOne` 的
`MI_SYS_FreeMmapLayout`、`MI_OS_AllocateIommuMemory` 等路径说明帧地址/映射
很可能不通过 DIP RIU buffer 寄存器，而是由 MI_SYS/IOMMU 与 MI_DISP 配合。
下一步必须转向：

1. 反汇编/跟踪 `MI_CAP` 的 `MI_SYS`/IOMMU 分配与 DIP 触发路径；
2. 抓取 MI_SYS/IOMMU 窗口的 idle/active 差异；
3. 继续查 `MI_DISP`/XC 的 HDMI 输入路由；
4. 在 mainline 需要实现对应的 MI_SYS/IOMMU 或找到等价的 DMA 寄存路径。

当前 TV mainline #290，de=1；mainline 视频捕获仍未实现。
