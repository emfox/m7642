# 145 · 停止整块 PM/CLK 64KB dump：读取后 TV/root 状态异常

本轮为了做 PM/CLK diff，尝试读取：

```text
0x1f200000..+0x10000
0x1f2c0000..+0x10000
```

结果：

- Android 侧用 `probeRW len=0x10000` 后，root loop 卡住，
  `/data/local/tmp/pm.out` 为 0，`tvroot.cmd` 消失；
- mainline 侧用 `/dev/mem` mmap 同样窗口后 TV 失联；
- 之前的“TV 网络/console 掉线”在多次大窗口 PM/CLK 访问后更频繁，
  更可能是读取了 PM/clock 块中不可读或带副作用的寄存器，而不是单纯
  SSH/WireGuard 或候选内核冻结。

因此：

- **停止整块 64KB PM/CLK 窗口读取**；
- 以后只对已知安全的小范围寄存器进行逐项读取；
- note 144 的“完整 PM/CLK diff”计划撤回，不再作为下一步；
- 这条经验也解释了部分候选测试（#121/#128 等）出现 TV 失联但候选未必
  真冻结的混淆来源。

TV 当前仍可通过 Android（ping/adb），但 root loop 状态需重启/修复；p8
stock；go2rtc/摄像头可用。
