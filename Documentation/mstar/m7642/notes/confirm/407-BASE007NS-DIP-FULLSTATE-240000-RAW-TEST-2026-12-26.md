# 407 · 全量 DIP 状态 + 0x1f240000 窗口 + raw capture 测试

## 1. 补齐 0x1f240000 窗口

此前只保存了 0x1f242000 窗口；DIP/中断窗口 0x1f240000 本次从 Android MI_CAP 后读取：

```text
active 0x1f240000 len 0x2000 (2048 words)
mainline 同窗口
active 非零 275，mainline 差异 235
```

注意：`HAL_XC_DIP_GetIntrStatus` 的 pipe0 地址是 0x1f240664；
该窗口确实有大量 DIP/显示控制字段，此前未对齐。

## 2. 驱动 raw 入口

新增 sysfs：

```text
/sys/kernel/mstar_hdmi_rx/dip_raw
```

它只执行 `mstar_dip_capture_one_frame()`（SWReset → Cpature2 → 轮询），
不覆盖已有寄存器状态。

内核提交：

```text
690d917ef0db misc: mstar_hdmi_rx: add raw DIP capture trigger for full state test
```

镜像：

```text
md5 6da63e53949fb60063683689d2678d81
kernel #304 SMP PREEMPT Sat Dec 26 16:44:48 CST 2026
```

## 3. 全量状态测试

在配置 SC/时钟后写入：

- active 0x1f240000 全部 2048 words；
- SetWinProperty after 的 0x1f266000 / 0x1f242000 / 0x1f260000 全部
  对应窗口 words；
- 驱动 CMA 基址 `c40/c44=8000/04e0`、`cc0/cc4=bf48/84e0`；
- `0x1f201764=0x11f`。

然后调用 `dip_raw`：

```text
dip_capture: 0 0
0x1f242c30 = 0
0x1f240664 = 0
0x1f266980 = 0x0003
CMA 0x9c100000 first 8 words = 0
de=1
```

恢复后 `de2=1`。

## 4. 结论

即使把所有已知 active/after 状态（包括漏掉的 0x240000 窗口）写入
mainline，再调用 raw capture，DIP 仍没有硬件状态/帧。因此缺口不是某个
可写配置寄存器，而是：

- DIP 引擎启动/使能序列（HAL_XC_DIP_Init/Enable 的硬件动作）；
- VOP/SC 显示输入路径。

当前 TV mainline #304，`de=1`；goal active（revision 11）。
