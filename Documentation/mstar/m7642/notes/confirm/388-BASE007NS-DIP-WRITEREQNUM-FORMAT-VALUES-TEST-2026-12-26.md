# 388 · DIP 格式索引实测与 WriteReqNum 更正后测试

## 1. Android 软件格式索引

用 `xc_memread` 读 utpa2k 全局 DIP 状态：

```text
x19 = 0xffffff8002700b68 (本次 boot)
[x19+0x348] = 2   (assembly #840)
```

`_HAL_XC_DIP_Write_ReqNum` 的表 `.rodata+1f760+0xe8`
（索引 0..8）为：

```text
0:2, 1:2, 2:4, 3:1, 4:2, 5:1, 6:1, 7:1, 8:1
```

所以格式索引为 2 时 `w22=4`，之前的 `w22=1` 假设错误。

## 2. 重新推导 WriteReqNum(480,0)

`_HAL_XC_DIP_Write_ReqNum(instance, w1=480, w2=0)` 在 `w22=4` 下：

```text
w0=32, w22=32/4=8, w19=480/8=60
循环找因子：
  第一个循环 w5 从16递减，最终 w5=15
  总和除法后到 1fe800 / 1fe8c0
  w5=14 -> 写 0x1f2660df8 低7位 = 0x0e
后在 1fe6a8 循环 w5 从64递减，最终 w5=60
  lsr w5,#1 = 30 -> 写 0x1f2660dbc 低7位 = 0x3c
```

因此实际瞬态写是：

```text
0x1f2660df8 低7位 = 0x0e
0x1f2660dbc 低7位 = 0x3c
```

此前误用 0x20/0x07。

## 3. mainline 测试

在已验证的配置上（SC 窗口对齐、SetBase0 双 CMA 基址、SetMiuSel 0x26fe44 bit0x800、
精确 Cpature2 pipe0 分支）分别测试：

1. WriteReqNum 两个瞬态值在 SWReset 前写入；
2. 在 SWReset 前后各写一次；
3. 再加 `0x1f267c14=2` 最后触发。

结果均为：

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

全部旧值已恢复，无 hang。

## 4. 结论

- 已修正 DIP 格式索引和 `_HAL_XC_DIP_Write_ReqNum` 的实际瞬态写值；
- 即使正确执行 WriteReqNum (0e/3c)、精确 Cpature2 分支、SetBase0 双 CMA 基址、
  SetMiuSel、SWReset、触发，DIP 状态仍全 0、CMA 无帧；
- 剩余缺口不是单个寄存器或单个函数参数，而是：
  - `SetWinProperty`/`SetWinProperty1` 的完整有序写和瞬态值尚未执行；
  - 显示/VOP/XC 输入路径在 mainline 未建立，DIP 可能没有有效输入；
  - DMA/MPool/IOMMU 或 DIP pipe 初始化可能缺失。

## 5. 当前状态与下一步

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧；
- 下一步按 trace 执行 `HAL_XC_DIP_SetWinProperty`/`SetWinProperty1` 的完整有序写
  （含 6 个 WriteReqNum 调用点的实际 214c28 路径）、并确认显示输入/ DIP pipe 初始化，
  不再只补静态位。
