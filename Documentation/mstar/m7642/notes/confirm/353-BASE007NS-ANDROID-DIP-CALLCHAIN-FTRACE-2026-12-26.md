# 353 · Android MI_CAP DIP 调用链（ftrace 成功）

## 1. ftrace 结果

Android `function` tracer + `set_ftrace_filter="*DIP*"` 成功记录
MI_CAP 一次 480x270 捕获（27ms，phy 0x26b3a000）的 171 条 DIP 调用：

```text
MI_CAP_CaptureStart
 -> MApi_XC_DIP_InitByDIP
    -> DIPIoctl -> MDrv_XC_DIP_Init -> HAL_XC_DIP_Init
       -> HAL_XC_DIP_SetOutputCapture
 -> MApi_XC_DIP_EnaInt -> DIPIoctl -> MDrv_XC_DIP_EnableIntr
 -> MApi_XC_DIP_SetOutputCapture -> MDrv_XC_DIP_SetOutputCapture
 -> MApi_XC_DIP_EnaInterlaceWrite
 -> MApi_XC_DIP_SetSourceScanType
 -> MApi_XC_DIP_SetOutputDataFmt
 -> MApi_XC_DIP_EnableY2R / EnableR2Y
 -> MApi_XC_DIP_SetAlpha
 -> MApi_XC_DIP_SwapRGB
 -> MApi_XC_DIP_SetDIPWinProperty
    -> MApi_XC_DIP_SetWindow
       -> HAL_XC_DIP_SetMiuSel
       -> HAL_XC_DIP_SetBase0
       -> HAL_XC_DIP_MuxDispatch -> HAL_XC_DIP_SetMux
       -> HAL_XC_DIP_SetWinProperty
       -> _HAL_XC_DIP_Write_ReqNum
       -> HAL_XC_DIP_SetWinProperty1
       -> HAL_XC_DIP_IMI_ENABLE
 -> MApi_XC_DIP_ClearInt / EnaInt
 -> MApi_XC_DIP_CapOneFrame
    -> DIPIoctl -> MDrv_XC_DIP_CaptureOneFrame
       -> HAL_XC_DIP_SWReset
       -> HAL_XC_DIP_CpatureOneFrame2
       -> 多次 HAL_XC_DIP_GetIntrStatus（约 30 次）
       -> HAL_XC_DIP_ClearIntr
 -> MApi_XC_DIP_GetBufInfo -> MDrv_XC_DIP_GetBufferInfo
 -> （MI_CAP_Open 收尾）MApi_XC_DIP_SetDIPRProperty_EX
    -> HAL_XC_DIP_SetDIPRMiuSel / SetDIPRProperty / MFDEC / DI
 -> MApi_XC_DIP_ReleaseResource
 -> MDrv_XC_DIP_EnableCaptureStream（disable）
    -> HAL_XC_DIP_EnableCaptureStream
       -> GetIntrStatus / ClearIntr / SWReset
```

完整 trace 文件：

`/home/emfox/coding/m7642-build/logs/dip-trace-capture.txt`

## 2. 关键结论

- MI_CAP 确实通过 `MApi_XC_DIP_CapOneFrame` → `MDrv_XC_DIP_CaptureOneFrame`
  → `HAL_XC_DIP_SWReset` + `HAL_XC_DIP_CpatureOneFrame2` 完成捕获；
- `HAL_XC_DIP_CpatureOneFrame2` 之后不是立即成功，而是轮询
  `HAL_XC_DIP_GetIntrStatus`，由 DIP 中断状态决定；
- `SetDIPWinProperty/SetWindow` 链路会调用
  `HAL_XC_DIP_SetMiuSel`、`SetBase0`、`MuxDispatch`、`SetMux`、
  `Write_ReqNum`、`SetWinProperty1`、`IMI_ENABLE`，这些是 mainline
  目前尚未完整模拟的 DIP 窗口/格式/路由部分；
- `HAL_XC_DIP_EnableCaptureStream` 的 enable/disable 路径是收尾/释放时
  重新配置流，而不是单独一个寄存器位；
- Android `kprobe_events` 不存在，无法直接抓参数；ftrace 只给出调用链。

## 3. mainline 当前状态

- TV 已恢复 mainline #290，`de=1`；
- Android 重启后 `cma_probe` 模块和 CMA 缓冲区已丢失，需要重新加载；
- 之前 mainline 只设置了 DIP 控制位和一次 `0x1f267c14` 触发，未执行
  `SetWindow`/`SetMiuSel`/`SetMux`/`IMI_ENABLE` 以及
  `CpatureOneFrame2` 的完整内部寄存器序列，因此无帧；
- 下一步应以这份调用链为准，逐函数提取 mainline 需要的寄存器写点，
  并重新加载 CMA 缓冲区进行捕获。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
