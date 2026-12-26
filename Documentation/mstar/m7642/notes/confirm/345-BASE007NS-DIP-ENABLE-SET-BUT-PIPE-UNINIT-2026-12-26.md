# 345 · DIP 使能位已置，但 DIP 状态/pipe 未初始化

## 1. mainline 读数（16 位）

```text
0x1f266c08 = 0x0400
0x1f267608 = 0x0400
0x1f267808 = 0x0400
0x1f201764 = 0x0121
0x1f242c30 = 0x0000
```

即 `HAL_XC_DIP_Enable` 的 bit0x400 三个写点已经是 0x400；
`Hal_SC_EnableCLK_for_DIP` 的时钟寄存器为 0x121（bit1=0，bit0=1）；
而 `0x1f242c30` 不是 0x7fc/0x7f8，而是 0。

## 2. Android DIP idle/active 对照

从已有快照：

```text
0x1f242c30/50/70/90/b0/d0/f0:
  idle   = 0x7fc
  active = 0x7f8
```

`0x1f266000/0x1f267000` 的 active/idle 差异：

```text
0x1f26613c 0x5500 -> 0x5000
0x1f267c14 0xa    -> 0x2
0x1f267c60 0x27   -> 0x1e
0x1f267c68 0x1e   -> 0x27
0x1f267d14 0x811f -> 0x11f
0x1f267d24 0x11f  -> 0x811f
0x1f267d44 0x11f  -> 0x811f
0x1f267dcc 0x11f  -> 0x811f
0x1f267dec 0x811f -> 0x11f
```

说明这些是 DIP 运行时的控制/状态变化，而不是简单使能位。

## 3. 判断

- DIP 的 bit0x400 使能写点已置位，不是“DIP enable 未打开”；
- `0x1f242c30` 在 mainline 为 0（不是 idle 的 7fc），说明 DIP 硬件/pipe
  尚未完成初始化，或者 DIP 状态寄存器在未初始化时为 0；
- 仅设置 `0x1f201764` bit1、写 0x1f242c30、或设置 0x266c08 位均不足以
  让 DIP 进入 idle 状态；
- 需要真正执行 DIP pipe/capture 初始化：

```text
DIPIoctl
  -> MDrv_XC_DIP_ConfigPipe / HAL_XC_DIP_Enable
  -> MDrv_XC_DIP_EnableCaptureStream / HAL_XC_DIP_EnableCaptureStream
  -> DIP 窗口/格式/缓冲区/中断
```

- `HAL_XC_DIP_Enable` 只是置 0x400，不能替代 `DIPIoctl` 初始化。

## 4. 下一步

1. 反汇编 `MDrv_XC_DIP_ConfigPipe_U2` 之外的 `DIPIoctl` 初始化命令流；
2. 找到 DIP pipe 的复位/初始化/时钟序列；
3. 在 mainline 模拟 DIP init 后确认 `0x1f242c30` 变为 0x7fc/0x7f8；
4. 再配置 DMA/MPool 缓冲区并触发捕获。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
