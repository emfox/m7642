# 93 · base007-ns：Android JOB_INT_MASK 与当前串口/测试状态

## 1. Android JOB_INT_MASK 实测

通过 ESP32/root 通道的 probeRW 读取 Android `0x1f341000`：

```text
JOB_INT_RAWSTAT = 0x00000000
JOB_INT_CLEAR   = 0x00000000
JOB_INT_MASK    = 0x00070007
JOB_INT_STAT    = 0x00000000
JOB_INT_JS_STATE= 0x00000000
```

mainline Panfrost 的 `JOB_INT_MASK=0x70007` 与 Android 完全一致；
slot 0/1/2 的 masked 位没有问题。

## 2. 当前状态

- TV 当前为 Android 可达状态（adb `sys.boot_completed=1`）；
- ESP32 串口端口 `192.168.10.66:2323` 仍为 connection timed out
  （ESP32 本身之前可 ping，但串口桥当前不可用）；
- 当前最新候选仍为 #64（JS_CONFIG bit15），没有新的上机候选；
- 最新记录提交为 `70a2837 docs: record JS_CONFIG bit15 candidate failure`。
