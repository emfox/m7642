# 304 · MI_CAP 活动期间的 DIP 寄存器快照（0x1f266000）

## 1. 方法

Android 上切到 HDMI3 后，读取 `0x1f266000..0x1f267fff`（0x2000）DIP 块：

1. `MI_CAP` 未运行（idle）时用 `probeRW` r32 抓取；
2. 启动 UAL `micap_server` stream：
   ```text
   micap_server 480 270 480 270 5 15
   ```
   在其运行期间再抓同一块；
3. 两次输出均完整 27704B 文本，解析为 2048 个 32-bit 值。

```text
logs/dip-idle-1f266000.txt
logs/dip-active-1f266000.txt
```

stream 日志：

```text
Capture opened: cap=0x21000003 display=0x36000000
Stream finished: stopped
```

Android 仍正常；`uptime` 从 0 min 到 1 min，未发生重启。

## 2. idle → active 差异

共 9 个 32-bit 值变化：

```text
0x1f26613c  0x00005500 -> 0x00005000
0x1f267c14  0x0000000a -> 0x00000002
0x1f267c60  0x00000027 -> 0x0000001e
0x1f267c68  0x0000001e -> 0x00000027
0x1f267d14  0x0000811f -> 0x0000011f
0x1f267d24  0x0000011f -> 0x0000811f
0x1f267d44  0x0000011f -> 0x0000811f
0x1f267dcc  0x0000011f -> 0x0000811f
0x1f267dec  0x0000811f -> 0x0000011f
```

`HAL_XC_DIP_SelectSourceScanType` 涉及的：

```text
0x1f266c04 = 0
0x1f267604 = 0
0x1f267804 = 0
```

在 idle/active 中均为 0，说明这条 MI_CAP 运行路径没有使用这三个 source-scan-type 分支的 bit15 配置；MI_CAP 的实参/寄存器路径还需结合其他 DIP 窗口和 HAL 参数继续确认。

## 3. 结论

- MI_CAP 活动时 DIP 块只改动了一小组控制/状态位，没有出现大块地址字段；
- DIP 的 buffer/DMA/源配置很可能分布在其他 DIP 窗口（如 0x1f067000、
  0x1f242000、0x1f607000）或 MI_DISP/XC 状态中；
- 下一步需要继续抓这些窗口的 idle/active 差异，并对照
  `HAL_XC_DIP_CpatureOneFrame2`/`SetOutputCapture`/`SetWinProperty` 反汇编，
  才能建立 mainline 可写入的最小 DIP 配置。

当前 TV 已恢复 mainline #290，`de=1`；mainline 视频捕获仍未实现。
