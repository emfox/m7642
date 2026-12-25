# 138 · HDMI RX 寄存器块可部分写入

Android HDMI RX 窗口 dump（`logs/android-hdmi-1f2e7000.hex`）首部：

```text
0x1f2e7000 = 0x00000005
0x1f2e7004 = 0x000000a9
0x1f2e7008 = 0x00000100
0x1f2e700c = 0x00000000
```

在 stable #72 mainline 上写回这 4 个值：

```text
before: 0x7000=0, 0x7004=0, 0x7008=0, 0x700c=0
write:  0x7000=5, 0x7004=0xa9, 0x7008=0x100, 0x700c=0
after:  0x7000=0, 0x7004=0, 0x7008=0x100, 0x700c=0
```

结论：

- `0x1f2e7008` 可写并保持，说明 HDMI RX block 不是完全不可访问；
- `0x1f2e7000/7004` 写 5/0xa9 不保持，可能为只读版本/状态寄存器或需要
  HDMI PHY/clock 先初始化；
- 下一步需要把 `Hal_HDMI_init` + `_Hal_tmds_PHYInit` / `MACInit` /
  `HDMIInit` 序列移植为测试程序，而不是把 Android 的只读状态值写进去。

当前 TV mainline #72，p8 stock；FCIE 可加载；摄像头/go2rtc 可用。
