# 414 · VOP 物理基址探测与候选使能测试

## 1. 信息源

- Android `/proc/iomem` 无 vop/mvop 区域；
- `/proc/device-tree` 无 vop/mvop 节点（只有中断名等）；
- `MDrv_MVOP_SetMMIOMapBase` 通过 `UtopiaIoctl` 注册 board 提供的映射，
  不在函数内固定物理地址；
- 之前从全局读到的 `[global+8]=0xffffff800a200000` 是 ioremap 虚拟地址，
  物理基址仍需 board/OSAL 上下文。

## 2. 候选基址测试

`HAL_MVOP_Enable` 写：

```text
base + 0x2000 + 0x638/0x63c = 0x200
base + 0x2000 + 0x838/0x83c = 0x200
```

按候选 `base=0x1f2e0000` 和 `base=0x1f000000` 写这些地址，再跑 DIP：

```text
dip_capture: 0 0
0x1f242c30 = 0
0x1f240664 = 0
CMA 0x9c100000 first 8 words = 0
de=1
```

恢复后 `de2=1`。候选基址无效或 VOP 不是简单使能。

## 3. 当前状态

TV mainline #304，`de=1`；无 DIP status/帧。
需要继续确认 VOP 物理基址（页表/board 信息）并移植完整 MVOP/VOP 上下文，
或找到能直接驱动 DIP 的最小 VOP 输入路径。

goal active（revision 11）。
