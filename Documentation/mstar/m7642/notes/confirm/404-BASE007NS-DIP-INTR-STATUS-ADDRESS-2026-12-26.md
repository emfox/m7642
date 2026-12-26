# 404 · DIP GetIntrStatus 地址复核与状态口径

## 1. HAL_XC_DIP_GetIntrStatus

复核 0x2033b8 反汇编：

```text
literal 0x203540 -> data
ldr w0, [x0, #16]  = 0x120332 (data+d0d80+16)
add w0, w0, w0      = 0x240664
x2 = _XC_RIU_BASE
ldrh w0, [x0, x2]  = 0x1f240664
```

所以 pipe0 的 DIP interrupt status 地址确为 **0x1f240664**，
不是 Android active 里看到的 0x1f242c30。

## 2. 状态口径

- Android MI_CAP active 快照：
  - `0x1f240664` 未在已保存的 0x1f242000 窗口内（0x240664 位于
    0x1f240000 窗口）；
  - `0x1f242c30` active=0x7f8 是另一 DIP pipe/status 状态，
    不代表 GetIntrStatus；
- mainline 当前：
  - 0x1f240664 轮询为 0；
  - 0x1f242c30 为 0；
  - 两者口径不同，但结果都说明 DIP 目前没有运行状态。

## 3. 当前状态

- TV mainline #300，`de=1`；
- 驱动 CMA 0x9c100000、SetBase0、DWIN sw_db、1080p 窗口状态已实现；
- `dip_capture` 返回 0 0，CMA 全 0，无帧；
- 缺 `HAL_XC_DIP_SetWinProperty`/`HAL_XC_DIP_Init`/VOP SC/DWIN 输入路径。

goal active（revision 11）。
