# 144 · PM/时钟完整窗口 diff 待测

为寻找 GPU 电源/时钟遗漏，尝试在 mainline 上 dump：

```text
0x1f200000..+0x10000  (PM)
0x1f2c0000..+0x10000  (CLK)
```

构建了静态 `memdump` 并通过 SSH 上传，但在大窗口读取期间 TV 再次
失联，PM/CLK diff 未完成。当前不能把“GPU 只在 job slot”作为结论；
还需要在 TV 稳定窗口内完成这两个窗口的 Android/mainline 对比。

TV 已通过 powercycle 回 Android（若有 Android boot_completed=1）；
p8 stock；FCIE 模块可加载；go2rtc/摄像头可用。后续优先：
1. 读取 mainline PM/CLK 小窗口或 C 程序一次性写串口；
2. Android probeRW 读同窗口；
3. 找出未被当前 Panfrost 初始化的 power/clock 位。
