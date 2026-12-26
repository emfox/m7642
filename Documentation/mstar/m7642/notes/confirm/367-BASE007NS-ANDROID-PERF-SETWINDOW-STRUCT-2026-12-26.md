# 367 · perf 抓 MDrv_XC_DIP_SetWindow 窗口指针并读取内存

## 1. 窗口指针

`MDrv_XC_DIP_SetWindow`（0x1720f0）system-wide perf 断点样品：

```text
x0 = 0xffffffc01bdaa780
x1 = 0xffffffc01bdaa084
x2 = 0x3d
x3 = 0
x4/x5 = 0
x6 = 0xffffffc01bdaa0c1
x7 = 0
```

在同一次 Android boot 中使用 `xc_memread` 模块读取
`x1=0xffffffc01bdaa084` 前 4 个 qword，得到十进制：

```text
v0 = 8447189807729213376
v1 = 8319681593390230638
v2 = 7802309768825108340
v3 = 4846793900123316847
```

转 hex/字节：

```text
v0 = 0x753a725fffffffc0  -> c0 ff ff ff 5f 72 3a 75
v1 = 0x7375725462616c6e  -> "nlabTrus"
v2 = 0x6c475f6576617774  -> "twave_Gl"
v3 = 0x4343455f6c61626f  -> "obal_ECC"
```

连接 v1-v3 可读作：

```text
nlabTrustwave_Global_ECC
```

## 2. 判断

- `MDrv_XC_DIP_SetWindow` 的 x1 指向的内存开头不是直接的 480x270/帧地址
  几何字段，而是包含 ASCII 字符串 `...nlabTrustwave_Global_ECC...`；
- 可能：
  1. x1 是某个名字/证书字符串而不是窗口结构；
  2. 窗口结构首部带名字字段；
  3. 传参约定与预期不同，窗口几何实际在别的参数/其他函数；
- 不能仅凭前 4 个 qword 还原窗口结构。

## 3. 已确认函数参数

```text
HAL_XC_DIP_SetBase0: x1=0x26b3a000 (帧 PA), x2=0x26bb8900
HAL_XC_DIP_SetMux:   x1=7, x2=0x1c, x3=0
HAL_XC_DIP_SetWinProperty: 480x270, x5=129600, x6=6
HAL_XC_DIP_SetOutputCapture: x1=1, x2=0
MDrv_XC_DIP_SetWindow: x1=含字符串的指针, x2=0x3d
```

## 4. 当前状态

- TV mainline #290，`de=1`；
- 重启后 cma_probe 未加载；
- 无 DIP 帧；
- 下一步需：
  1. 在同一次 boot 中读取 x1 附近更多字段/跟随指针；
  2. 或抓 `MDrv_XC_DIP_SetWinProperty` 的多个参数（x0-x7），
     确认窗口几何来源；
  3. 继续还原 `CpatureOneFrame2` 完整寄存器序列。
