# 319 · INFO_BUFFER preload 实验：memset 被后续 put64 覆盖

## 1. 实验

为了在 Android 上设置 `INFO_BUFFER` 非 0 以测试调用方 buffer，编写 ARM32
preload `memset_infobuf.so`：当遇到 0xf0 字节 memset 时，在 `info+0xb0`
写入 64-bit 物理地址 0x42300000。

运行：

```text
LD_PRELOAD=/data/local/tmp/memset_infobuf.so \
  micap_server --once pre2.ppm 480 270 480 270 1 0
```

结果 MI_CAP 仍返回：

```text
Capture opened: cap=0x21000003 display=0x36000000
Captured one 480x270 frame in 34 ms at physical 0x26b3a000
Frame written to /data/local/tmp/pre2.ppm
```

读取目标 PA 0x42300000：

```text
1024 words, 0 nonzero
```

## 2. 原因

UAL `micap_capture_server.c` 在 `memset(info, 0, sizeof(info))` 之后又显式执行：

```c
put64(info + INFO_BUFFER, 0);
```

因此 preload 在 memset 里设置的 INFO_BUFFER 被随后的 `put64(...,0)` 覆盖；
MI_CAP 仍走内核分配（MMA）路径，返回 0x26b3a000，0x42300000 全 0。

## 3. 当前边界

- 还没有证明 INFO_BUFFER 是否支持物理/BA buffer；
- 需要修改 UAL server 的 `put64(info+0xb0,0)` 或其后的 store，
  或写一个最小 MI_CAP caller，在 `CaptureOne` 前保持 INFO_BUFFER 非 0；
- 若 INFO_BUFFER 可用，mainline 仍需要 MI_CAP/DIP/MI_DISP 的内核实现，
  但可省掉 MMA buffer 分配。

当前 TV 已恢复 mainline #290，`de=1`；mainline 视频捕获仍未实现。
