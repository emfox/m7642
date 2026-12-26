# 352 · Android 动态追踪能力检查：无 kprobe_events，ftrace 可用

## 1. Android 检查

启动 Android 后检查 `/sys/kernel/debug/tracing`：

```text
available_events
available_filter_functions
available_tracers
buffer_size_kb
current_tracer
enabled_functions
events
...
```

`kprobe_events` 不存在（`ls` 无结果），说明该 Android 4.9 内核没有
启用 kprobe events 或未暴露；无法用 kprobe 直接读取
`MDrv_XC_DIP_EnableCaptureStream` 的 enable/pipe 参数。

`kallsyms` 中可见：

```text
0000000000000000 t HAL_XC_DIP_CpatureOneFrame2 [utpa2k]
0000000000000000 t MDrv_XC_DIP_SetBuffer [utpa2k]
0000000000000000 t HAL_XC_DIP_SetBuffer [utpa2k]
0000000000000000 t MDrv_XC_DIP_EnableCaptureStream [utpa2k]
```

地址被隐藏（kptr_restrict/权限），但符号存在。

## 2. 可用替代

ftrace 可用：

- `available_filter_functions`；
- `current_tracer`（可能支持 function/function_graph）；
- `events`。

可以设置 `set_ftrace_filter` 为 DIP 相关函数，录制 MI_CAP 捕获过程中的
函数调用顺序，确认：

- MI_CAP 是否调用 `MDrv_XC_DIP_EnableCaptureStream`；
- `HAL_XC_DIP_CpatureOneFrame2` / `HAL_XC_DIP_SetBuffer` 的调用链；
- 是否经过 `DIPIoctl`、`MDrv_XC_DIP_ConfigPipe_U2` 等。

无法直接读取参数/pipe；pipe 可能需通过调用链或不同的 HAL helper
分支推断。

## 3. 当前状态

- TV 已恢复 mainline #290，`de=1`；
- 重启 Android/mainline 后 `cma_probe` 模块和 CMA 缓冲区未加载；
- 需要重新加载 `cma_probe.ko` 才能继续 DIP 缓冲区测试；
- 未获得视频帧。

## 4. 下一步

1. 重新加载 `cma_probe.ko`，恢复 CMA 缓冲区地址；
2. 在 Android 上用 ftrace function_graph 追踪
   `MDrv_XC_DIP_EnableCaptureStream`、`HAL_XC_DIP_EnableCaptureStream`、
   `HAL_XC_DIP_CpatureOneFrame2`、`HAL_XC_DIP_SetBuffer`；
3. 结合 MI_CAP 成功捕获，确认 DIP pipe 与调用路径；
4. 回到 mainline 模拟该路径并检查 CMA 帧。
