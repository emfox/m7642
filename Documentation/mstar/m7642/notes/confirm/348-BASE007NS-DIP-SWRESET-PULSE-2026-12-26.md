# 348 · DIP SWReset 脉冲验证；流使能/触发仍未实现

## 1. HAL_XC_DIP_SWReset

`HAL_XC_DIP_SWReset`（0x202c9c，0x3d0）按 pipe 分支：

- pipe 0：先置位 `0x1f2669fc` bit0，随后清 bit0；
- pipe 1：走 `0x133000 + 0xbe6`（或 0x267xxx）窗口；
- pipe 2：走 `0x133000 + 0xce6` 窗口；
- 同时写 DIP 局部状态字（x20+0x110 等）。

`MDrv_XC_DIP_EnableCaptureStream`（0x172970）：

```text
enable != 0:
  HAL_XC_DIP_SWReset(instance, pipe)
  HAL_XC_DIP_EnableCaptureStream(instance, enable, pipe)
enable == 0:
  HAL_XC_DIP_EnableCaptureStream(instance, 0, pipe)
  HAL_XC_DIP_GetIntrStatus
  HAL_XC_DIP_ClearIntr
  HAL_XC_DIP_SWReset
```

## 2. mainline 关键 stream 候选状态

mainline #290 与 Android DIP idle 一致：

```text
0x1f2669b8 = 0
0x1f266c0c = 0x10
0x1f267808 = 0x400
0x1f26780c = 0x10
0x1f2669fc = 0xA004
0x1f266c08 = 0x400
0x1f267608 = 0x400
0x1f201764 = 0x121
```

## 3. SWReset 脉冲测试

写入 DIP clock `0x1f201764=0x11f`，执行 reset 脉冲：

```text
0x1f2669fc: 0xA004 -> 0xA005 -> 0xA004
```

读回后：

```text
0x1f242c30 = 0
0x1f242c50 = 0
0x1f242c70 = 0
0x1f242c90 = 0
0x1f2669b8 = 0
0x1f266c0c = 0x10
0x1f267808 = 0x400
de_stable = 1
```

恢复 `0x1f201764=0x121`，仍 `de=1`。

## 4. 结论

- DIP 控制寄存器与 Android idle 基本一致，且 SWReset 脉冲可执行；
- 但 DIP 状态寄存器 `0x1f242c30..` 保持 0，说明需要真正的
  `HAL_XC_DIP_EnableCaptureStream` 使能/触发，而不是 reset；
- `HAL_XC_DIP_EnableCaptureStream`（0x2135a8，0xca8）会写多个
  `0x1f266/267` 寄存器（例如 +0x2669b8/+0x266c0c/+0x267808 等）；
- 下一步需完整提取其 pipe/enable 分支中的寄存器写点，并在 mainline
  执行一次使能流动作，同时继续确认 DIP 输入路由与缓冲区。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
