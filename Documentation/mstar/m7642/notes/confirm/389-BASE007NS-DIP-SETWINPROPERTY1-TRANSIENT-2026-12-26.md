# 389 · HAL_XC_DIP_SetWinProperty1 瞬态写与 IMI_ENABLE

## 1. MDrv_XC_DIP_SetWinProperty 调用点

`MDrv_XC_DIP_SetWinProperty`（0x172b14）结尾：

```text
172e98: HAL_XC_DIP_SetWinProperty(...)
172ed4: HAL_XC_DIP_SetWinProperty1(instance, x1=x28, w2=w20)
172eec: HAL_XC_DIP_IMI_ENABLE(instance, w1=..., w2=w20)
```

- `w20` 是 MDrv 的 pipe 参数（前面传给 `HAL_XC_DIP_GetDataFmt`），pipe0 为 0；
- `x28` 在 MDrv 入口后由 `ldurh w28,[x25,#1]` 从窗口结构加载；
- 因而 `HAL_XC_DIP_SetWinProperty1` 实际参数为 `(instance, x1=窗口宽, w2=pipe0)`。

## 2. HAL_XC_DIP_SetWinProperty1 的 pipe0 写点

`HAL_XC_DIP_SetWinProperty1`（0x208d20）w2=0 路径：

```text
uxth w4, w1
ubfx x1, x1, #16, #16
0x1f2660d80 = w4       (low16)
0x1f2660d84 = high16   (bits16..31)
```

Android active 快照中：

```text
0x1f2660d80 = 0
0x1f2660d84 = 0
```

说明这两个也是捕获后被清的瞬态字段。按窗口宽 480（0x1e0）推断应写：

```text
0x1f2660d80 = 0x01e0
0x1f2660d84 = 0x0000
```

## 3. IMI_ENABLE

`HAL_XC_DIP_IMI_ENABLE`（0x2102c0）在 w1==1 时只调用 `printk`，无任何
硬件寄存器写点。

## 4. 测试

把 SetWinProperty1 两个瞬态值加入当前已实施序列：

```text
SC 窗口对齐 + SetBase0 双 CMA 基址 + SetMiuSel 26fe44
+ WriteReqNum 0x2660df8=0x0e / 0x2660dbc=0x3c（SWReset 前后）
+ 0x1f2660d80=0x1e0 / 0x1f2660d84=0（SWReset 前）
+ 精确 Cpature2 pipe0 分支 + 0x1f267c14=2
```

结果仍：

```text
poll1..poll100 = 0
CMA_AFTER nz32 = 0 (PA=0x9c100000)
0x1f242c30..cf0 = 0
0x1f240664 = 0
0x1f2669f0 = 0x8000
0x1f266c0c = 0x110
0x1f266ca4 = 0
0x1f2669b8 = 0
0x1f267c14 = 0
de_stable = 1
```

已恢复全部旧值，无 hang。

## 5. 结论与下一步

- `SetWinProperty1` 的瞬态窗口宽写和 `IMI_ENABLE`（无硬件写）已确认并测试；
- 仍无 DIP 状态/中断/CMA 帧；
- 剩下的缺口包括：
  1. `HAL_XC_DIP_SetWinProperty`（0x214288，0x6fa0）内部其余完整有序写/瞬态；
  2. 显示/VOP/XC 输入路径（mainline 仍无 VOP/display 输入驱动）；
  3. DIP pipe/DMA/MPool 初始化。
- TV mainline #290，`de=1`；cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`。
