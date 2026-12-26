# 370 · perf 捕获上下文结构前 4 qword

## 1. 本次样本

`MDrv_XC_DIP_CaptureOneFrame`（0x172a38）perf 断点：

```text
x0 = 0xffffffc02d21e480  (instance)
x1 = 0                   (pipe 0)
x2 = 0xffffffc022908e80  (上下文指针)
x3 = 0xffffff8001248100
x6 = 0xffffffc06ac00000
x7 = 0x180000000
```

同一次 boot 用 `xc_memread` 读取 x2 指向内存前 4 个 qword：

```text
v0 = 12884901888 = 0x300000000
v1 = 0
v2 = 0
v3 = 0
```

## 2. 结论

- 捕获上下文首 4 个 qword 不是帧 PA、480/270 或窗口字段；
- 首 qword 为 `0x300000000`，其余为 0；可能是 flags/状态字段；
- 需要读取该结构更多偏移或抓取 `MDrv_XC_DIP_SetWinProperty` /
  `HAL_XC_DIP_SetWinProperty` / `HAL_XC_DIP_SetOutputCapture` 的完整参数；
- 当前仍不能确定 mainline 缺失的关键寄存器/捕获序列。

## 3. 当前状态

- TV mainline #290，`de=1`；
- 重启后 cma_probe 未加载；
- 无 DIP 帧；
- 已确认 DIP pipe=0、SetBase0 帧 PA、SetMux 7/0x1c、SetWinProperty
  480x270、SetOutputCapture enable。

下一步：
1. 读取 x2 上下文结构更多偏移（+0x20/+0x40/...）；
2. 抓取 `MDrv_XC_DIP_SetWinProperty` 的 x0-x7 完整参数；
3. 继续恢复 `CpatureOneFrame2` 完整寄存器序列。
