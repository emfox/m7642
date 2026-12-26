# 320 · 最小 MI_CAP INFO_BUFFER caller 在 LD_PRELOAD 构造器中崩溃

## 1. 尝试

写 ARM32 `.so` `probe_micap_infobuf.so`，在 constructor 中：

```text
dlopen(/vendor/lib/libmi3.so)
MI_SYS_Init(NULL)
MI_CAP_Init(zero[4])
MI_CAP_Open(zero[4], &cap)
MI_DISP_Init(zero[16])
MI_DISP_GetHandle("MI_DISP_HD%d", &display)
MI_CAP_ConnectInput(cap, display, &zero)
MI_CAP_CaptureOne(cap, info, result)
  INFO_BUFFER = 0x42300000
```

运行：

```text
LD_PRELOAD=probe_micap_infobuf.so LD_LIBRARY_PATH=/vendor/lib:/system/lib \
  /system/bin/sh -c true
```

输出：

```text
[micapbuf] begin
init
Init wrapper sys mutex successful. Pid:5999
```

之后没有任何 `open/cap/done`；Android 随后重启，目标 0x42300000 仍全 0。

## 2. 结论

- 在 busybox `sh` + LD_PRELOAD 构造器进程中直接调用 MI_CAP 会崩溃；
- 原因未定：可能是 MI_SYS/MI_CAP 要求 native server 进程环境、`MI_SYS_Init`、
  或 `MI_CAP_Init` 之后某步初始化不满足；
- 这**不能**证明 INFO_BUFFER 不支持 caller buffer；只说明该最小调用方式不可行；
- 真正的 `micap_server` native 进程能正常完成 Open/Capture，说明 MI_CAP
  必须放在原生 Android 进程中调用。

## 3. 下一步

- 改为修改 `micap_server` binary（在 `put64(info+INFO_BUFFER,0)` 处写入
  0x42300000）或在 NDK native build 中增加 INFO_BUFFER 参数；
- 如果 INFO_BUFFER 接受 caller buffer，再确认 PA/BA/VA 类型；
- 当前仍无 mainline 视频捕获。

当前 TV 已恢复 mainline #290，de=1。
