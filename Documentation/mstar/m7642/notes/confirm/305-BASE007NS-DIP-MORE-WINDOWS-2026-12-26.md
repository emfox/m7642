# 305 · MI_CAP idle/active：0x1f242000 DIP 窗口差异

## 1. 抓取

Android + HDMI3 源，MI_CAP 未运行/运行中分别读取：

```text
0x1f067000 (0x2000)
0x1f242000 (0x2000)
0x1f607000 (0x2000)
```

每块输出 27704B 文本、2048 个 32-bit 值；stream 日志仍是：

```text
Capture opened: cap=0x21000003 display=0x36000000
Stream finished: stopped
```

## 2. 差异

### 0x1f067000

idle = active，0 个差异。

### 0x1f607000

idle = active，0 个差异。

### 0x1f242000

7 个 32-bit 值变化（其余 2041 个相同）：

```text
0x1f242c30  0x7fc -> 0x7f8
0x1f242c50  0x7fc -> 0x7f8
0x1f242c70  0x7fc -> 0x7f8
0x1f242c90  0x7fc -> 0x7f8
0x1f242cb0  0x7fc -> 0x7f8
0x1f242cd0  0x7fc -> 0x7f8
0x1f242cf0  0x7fc -> 0x7f8
```

这组寄存器位于 0x1f242000 窗口，地址步长 0x20；MI_CAP 期间从 `0x7fc`
变为 `0x7f8`。它们更像控制/状态位，未出现明显的 buffer 物理地址变化。

## 3. 结论

- MI_CAP 活动态在已查的 DIP 窗口中只改动少量控制/状态位；
- 还没有定位 DIPR 的 buffer 地址、DMA 寄存器与输入源寄存器；
- 0x1f067000、0x1f607000 在该 MI_CAP 路径中完全不变；
- 下一步需继续看 `HAL_XC_DIP_CpatureOneFrame2` / `SetOutputCapture` /
  `SetWinProperty` 的反汇编写入点，以及 MI_DISP/XC 窗口/输入路由；
- mainline 视频捕获仍未实现；当前 TV 恢复 mainline #290，de=1。
