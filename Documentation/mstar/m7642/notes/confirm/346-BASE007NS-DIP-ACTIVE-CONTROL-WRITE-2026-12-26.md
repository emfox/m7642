# 346 · DIP active 控制位可写，但 DIP 状态仍未运行

## 1. mainline 基线

```text
0x1f26613c = 0
0x1f267c14 = 0
0x1f267c60 = 0
0x1f267c68 = 0
0x1f267d14 = 0
0x1f267d24 = 0
0x1f267d44 = 0
0x1f267dcc = 0
0x1f267dec = 0
0x1f242c30 = 0
0x1f201764 = 0x121
```

## 2. 写入 Android DIP active 控制值

同时把 DIP clock 置为 0x123，并写入：

```text
0x1f26613c = 0x5000
0x1f267c14 = 0x2
0x1f267c60 = 0x1e
0x1f267c68 = 0x27
0x1f267d14 = 0x11f
0x1f267d24 = 0x811f
0x1f267d44 = 0x811f
0x1f267dcc = 0x811f
0x1f267dec = 0x11f
```

回读：

```text
0x1f26613c = 0x5000   OK
0x1f267c14 = 0        写入 0x2 被清
0x1f267c60 = 0x1e     OK
0x1f267c68 = 0x27     OK
0x1f267d14 = 0x11f    OK
0x1f267d24 = 0x811f   OK
0x1f267d44 = 0x811f   OK
0x1f267dcc = 0x811f   OK
0x1f267dec = 0x11f    OK
0x1f201764 = 0x123    OK
de_stable = 1
```

但 DIP 状态：

```text
0x1f242c30 = 0
0x1f242c50 = 0
0x1f242c70 = 0
0x1f242c90 = 0
0x1f242cb0 = 0
0x1f242cd0 = 0
0x1f242cf0 = 0
```

全部仍为 0。恢复基线后 `0x1f201764=0x121`，`de=1`。

## 3. 结论

- DIP 控制寄存器可写，写入的值大部分能回读；
- 0x1f267c14 的 0x2 位被硬件清除（可能是状态/自动位）；
- 仅写 active 控制位 + clock 还不能让 DIP 状态寄存器从 0 变为
  0x7fc/0x7f8；
- 可能仍缺少：
  1. HDMI3 的 DVI/SC 输入路由（本轮未写入 DVI/SC）；
  2. `MDrv_XC_DIP_EnableCaptureStream`/`HAL_XC_DIP_EnableCaptureStream`
     或 stream trigger；
  3. DIP 输入源/窗口/DMA 配置。
- 需要把 DVI/SC HDMI3 值、DIP active 控制和 capture stream 组合后再验证。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
