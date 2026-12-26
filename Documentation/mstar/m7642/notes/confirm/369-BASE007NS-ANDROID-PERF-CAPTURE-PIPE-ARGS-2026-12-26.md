# 369 · perf 捕获 DIP CaptureOneFrame 参数（pipe=0）

## 1. HAL_XC_DIP_CpatureOneFrame2（0x203550）

system-wide perf 断点样本：

```text
x0 = 0xffffffc0384e1080  (instance)
x1 = 0                   (pipe)
x2 = 0
x3 = 0xffffff8001246100  (返回/调用地址)
x4 = 0
x5 = 0
x6 = 0xffffffc06ac00000
x7 = 0x180000000
```

## 2. MDrv_XC_DIP_CaptureOneFrame（0x172a38）

```text
x0 = 0xffffffc0384e1080  (instance)
x1 = 0                   (pipe)
x2 = 0xffffffc03475e680  (DIP 捕获上下文/结构指针)
x3 = 0xffffff8001246100
x4 = 0
x5 = 0
x6 = 0xffffffc06ac00000
x7 = 0x180000000
```

## 3. 结论

- MI_CAP 的 DIP 捕获使用 **pipe 0**；
- `HAL_XC_DIP_CpatureOneFrame2` 的 x1=0，确认前面 SetBase0 走的 pipe0
  分支；
- `MDrv_XC_DIP_CaptureOneFrame` 的 x2=0xffffffc03475e680 是指向
  DIP 上下文/捕获参数结构的指针，下一步可在同一次 boot 中读取该结构，
  寻找 frame buffer/DIP 窗口/输出寄存器相关字段。

## 4. 当前状态

- TV mainline #290，`de=1`；
- 重启后 cma_probe 未加载；
- 无 DIP 帧；
- 已确认 SetBase0（帧 PA）、SetMux（7/0x1c）、SetWinProperty
  （480x270）、SetOutputCapture（enable）、CaptureOneFrame（pipe0）。

## 5. 下一步

在同一次 Android boot 中：
1. perf 抓 `MDrv_XC_DIP_CaptureOneFrame` 的 x2 指针；
2. 用 `xc_memread` 模块读取该结构更多字段；
3. 结合主窗口/捕获目标，继续还原 mainline DIP capture 寄存器序列。
