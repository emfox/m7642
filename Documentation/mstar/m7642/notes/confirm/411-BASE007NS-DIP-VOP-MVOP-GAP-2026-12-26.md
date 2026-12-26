# 411 · VOP/MVOP 依赖与 mainline 缺口

## 1. vendor VOP/MVOP

`utpa2k.ko` 中存在：

```text
MDrv_MVOP_Enable_V2      0x51c418
MDrv_MVOP_SubEnable_V2   0x51f358
HAL_MVOP_Enable          0x52f0b0
HAL_MVOP_Init            0x52ea18
```

反汇编：

- `MDrv_MVOP_Enable_V2` 获取 OSAL_MVOP 互斥、调用
  `HAL_MVOP_SetMIUReqMask`、`HAL_MVOP_Enable`；
- `HAL_MVOP_Enable` 主要写 MVOP 私有状态结构（+1592/1596/2104/2108
  等字段）和标志字节，不是直接写 RIU 寄存器；
- 这些函数依赖 vendor MVOP 上下文/OSAL，mainline 没有对应 VOP 驱动。

## 2. DIP 与 VOP

- Android idle 时 `0x1f242c30=0x7fc`，active 捕获后 `0x7f8`；
- mainline 为 0；
- 之前已把 active/idle 0x240000、0x242000、0x266000、0x260000
  的全部可写状态写入 mainline，DIP 状态仍为 0；
- 因此不是缺某个 DIP 前向配置位，而是缺 VOP/SC 显示输入路径，
  DIP 引擎没有被上游显示时序驱动。

## 3. 当前状态

TV mainline #304，`de=1`；driver CMA、SetBase0、DWIN sw_db、
1080p/4K 窗口状态、0x240000 窗口均试验过；无 DIP status/帧。

下一步是移植 VOP/SC 显示输入栈，或在 mainline 中补一条能把显示时序
接到 DIP 的最小 VOP 输入路径。goal active（revision 11）。
