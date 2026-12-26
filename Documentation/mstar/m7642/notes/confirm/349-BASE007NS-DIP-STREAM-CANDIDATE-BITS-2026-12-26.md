# 349 · DIP stream enable 候选位测试仍不改变 DIP 状态

## 1. HAL_XC_DIP_EnableCaptureStream 的 RIU 写点

从反汇编（0x2135a8）提取到 DIP stream enable/disable 候选位：

```text
0x1f2669b8 (offset 2488)  bit0x800  (mask 0xf7ff / 0x0800)
0x1f266c0c (offset 3084)  bit0x100  (mask 0xfeff)
0x1f267808 (offset 2056)  bits 8..10 (OOR 0x400)
0x1f26780c (offset 2060)  bit0x100
0x1f2669fc (offset 2556)  bit0 (SWReset)
0x1f2679fc (offset 2556)  相关窗口
0x1f266c08 (offset 3080)  bits 8..10
0x1f2669f0 (offset 2544)  bit15 附近
0x1f2677fc (offset 2044)  bit6 附近
```

函数按 pipe（w2）和 enable（w1）分支，另有
`HAL_XC_DIP_GetIntrStatus` / `HAL_XC_DIP_ClearIntr` 调用。

## 2. mainline 测试

mainline #290，`de=1`，设置 DIP clock：

```text
0x1f201764 = 0x11f
```

设置 stream 候选：

```text
0x1f2669b8 = 0x800
0x1f266c0c = 0x110
0x1f26780c = 0x110
```

回读均一致。然后写 `0x1f267c14 = 0x2` 作为触发候选（回读仍为 0）。
DIP 状态仍为：

```text
0x1f242c30 = 0
0x1f242c50 = 0
0x1f242c70 = 0
0x1f242c90 = 0
0x1f2669b8 = 0x800
0x1f266c0c = 0x110
0x1f26780c = 0x110
de_stable = 1
```

随后恢复：

```text
0x1f2669b8 = 0
0x1f266c0c = 0x10
0x1f26780c = 0x10
0x1f267c14 = 0
0x1f201764 = 0x121
de = 1
```

## 3. 结论

- 这些 stream enable 候选位可写且可回读，但单独设置不改变
  `0x1f242c30..` 状态；
- `0x1f267c14=0x2` 仍自动清零，但其含义未见为有效触发；
- DIP 可能还需要：
  - 正确的 pipe（当前代码支持 pipe 0/1/2，MI_CAP 对应关系未确认）；
  - `MDrv_XC_DIP_EnableCaptureStream` 的 enable/disable 全过程；
  - DIP window/format/source 及 DMA 缓冲区；
  - 或 DIP 状态寄存器的 0 并不等同于“未运行”，需直接配置捕获和
    缓冲区触发后检查帧。
- 下一步应确认 MI_CAP 使用哪个 DIP pipe，并在配置窗口/缓冲区后做
  一次直接捕获尝试，而不是只读 `0x1f242c30`。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
