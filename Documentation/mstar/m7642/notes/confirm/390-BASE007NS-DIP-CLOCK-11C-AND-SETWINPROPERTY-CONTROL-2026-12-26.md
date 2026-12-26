# 390 · DIP 时钟寄存器实测、SetWinProperty 控制位与验证

## 1. Android 时钟窗口 0x1f201750 实测

已有 Android 日志 `sc-201750_hdmi3.txt` / `sc-201750_home.txt`：

```text
0x1f201750 = 0x00001810
0x1f201754 = 0x00000004
0x1f201758 = 0x00000110
0x1f20175c = 0x00000108
0x1f201760 = 0x00000000
0x1f201764 = 0x0000011c
0x1f201768 = 0x00000010
0x1f20176c = 0x00000000
```

此前 mainline 脚本一直写：

```text
0x1f201764 = 0x11f
```

而 Android 实测为 **0x11c**（bit0/bit1 为 0）。两者差 bits0/1。

## 2. 0x11c 重测

在当前最全 DIP 序列（SC 窗口对齐、SetBase0 双 CMA 基址、SetMiuSel
0x26fe44、WriteReqNum 0x0e/0x3c、SetWinProperty1 0x2660d80=0x1e0、
精确 Cpature2 分支、0x267c14=2 触发）上：

1. 将 0x1f201764 改为 0x11c；
2. 对齐 0x1f201750 窗口其余值（1810/110/108/0/10/0）。

结果仍为：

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

## 3. HAL_XC_DIP_SetWinProperty 的控制位写

`HAL_XC_DIP_SetWinProperty`（0x214288，7182 行）自身还包含多处对
`0x1f2669fc`、`0x1f2669f0`、`0x1f266c08` 等的条件写：

- 0x2669fc bits（mask 0xffbf、0xfeff、0xcfff 等）；
- 0x2669f0 bits（mask 0xbfff 等）；
- 0x266c08 bits（OR 0x8000 等）；
- 以及 451 条 `strh/strb`，其中大量读改写。

这些读写依赖入口参数、格式索引、pipe 和多个软件状态；本次只执行了
子函数（SetMiuSel/SetBase0/SetMux/WriteReqNum/SetWinProperty1）的瞬态写，
没有按实际路径执行 `HAL_XC_DIP_SetWinProperty` 自身的全部条件 RMW/位序列。

## 4. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧。

## 5. 下一步

按 `HAL_XC_DIP_SetWinProperty` 的实际参数与格式/pipe 分支，逐条提取并执行
其 `0x2669fc/0x2669f0/0x266c08` 等控制位写入与顺序，再执行已映射的
WriteReqNum、SetWinProperty1、SWReset 和 Cpature2。
