# 302 · MI_CAP 底层是 DIP/XC：可移植入口在 utpa2k 的 HAL_XC_DIP

## 1. 证据

`mik.ko` 的 `MI_CAP_*` 导入：

```text
MApi_XC_DIP_GetResource / ReleaseResource
MApi_XC_DIP_InitByDIP
MApi_XC_DIP_SetDIPRProperty / SetDIPWinProperty / SetWindow
MApi_XC_DIP_SetOutputCapture / SetSourceInfo / SetInputSource
MApi_XC_DIP_CapOneFrame / CapOneFrameFast
MApi_XC_DIP_Ena / EnaInt / ClearInt / GetBufInfo
...
```

`MI_CAP_CaptureOne` 自身主要做参数校验、锁、内存/映射处理；DIP 调用集中在：

```text
MI_CAP_Open             -> MApi_XC_DIP_GetResource / SetDIPRProperty_EX / ReleaseResource
MI_CAP_GetConnected     -> MApi_XC_DIP_InitByDIP / SetOutputCapture / SetWindow / SetSourceInfo / ...
MI_CAP_CaptureStart     -> MApi_XC_DIP_InitByDIP / SetOutputCapture / SetInputSource / SetSourceInfo
MI_CAP_ProcessBufDone   -> MApi_XC_DIP_InitByDIP / SetDIPWinProperty / SetWindow / CapOneFrameFast
MI_CAP_CaptureStop      -> MApi_XC_DIP_Ena / EnaInt / ClearInt / ReleaseResource
```

`utpa2k.ko` 中：

```text
MApi_XC_DIP_CapOneFrameFast
  -> kmem_cache_alloc_trace
  -> UtopiaIoctl(instance, cmd=0xb, arg)       # DIP command 0xb

MDrv_XC_DIP_CaptureOneFrame
  -> HAL_XC_DIP_SWReset
  -> HAL_XC_DIP_CpatureOneFrame2
  -> HAL_XC_DIP_GetIntrStatus
  -> HAL_XC_DIP_ClearIntr
  -> MsOS_DelayTask

MDrv_XC_DIP_SetOutputCapture
  -> HAL_XC_DIP_SetOutputCapture
MDrv_XC_DIP_SetSourceInfo
  -> HAL_XC_DIP_SetSourceInfo
MDrv_XC_DIP_EnableCaptureStream
  -> HAL_XC_DIP_EnableCaptureStream
```

**关键结论：`MDrv_XC_DIP_CaptureOneFrame` 直接调用 `HAL_XC_DIP_*`，没有走
`UtopiaIoctl`/xcker。** `HAL_XC_DIP_*` 都在 utpa2k 内，说明 DIP 捕获硬件路径在
utpa2k 中可直接分析/移植；之前只看到 `MApi_XC_DIP` 的 `UtopiaIoctl(0xb)` 入口，
被这一层包装遮住了。

## 2. 对 mainline 的意义

可以按以下子集推进，不必先移植整个 MI/VSS：

1. 从 `utpa2k` 提取 `HAL_XC_DIP_*` 和 `MDrv_XC_DIP_*` 的寄存器访问/时序
   （CaptureOneFrame2、SetSourceInfo、SetWindow、SetOutputCapture、
   SetDataFmt、SetY2R/R2Y、EnableCaptureStream、SWReset、Intr）；
2. 先做一个最小 mainline DIP 捕获/测试模块，验证“能触发 DIP 写入目标 buffer”；
3. 再补 `MI_DISP`/XC 的输入源路由：`MI_CAP` 的 DIP 捕获的是**当前显示
   输出**（Android 上通过 MI_DISP 切换 HDMI3 输入），所以 mainline 还需把
   HDMI RX 输入接到 VOP/XC；这是下一个大块；
4. 参考 `mik` 的 `MI_CAP_*` 实现（反汇编/结构体）补齐 MI_CAP 会话/内存管理。

## 3. 仍需解决

- `MI_CAP` 是**屏幕捕获**语义：Android UAL 通过 MI_DISP 把 HDMI3 输入送到显示，
  再让 DIP 捕获显示输出；mainline 需要实现/移植 **MI_DISP/XC 输入路由**，否则
  即使 DIP 能抓帧也抓不到 HDMI RX 输入。
- `mik.ko` 的 `MI_CAP`、`MI_DISP` 及 `utpa2k` 的 XC/VDEC 依赖仍是闭源 4.9；
  需要继续从二进制提取或重写。
- 目前 mainline 仍只有 HPD/EDID/PHY/DE-lock（#290，de=1），视频帧捕获未实现。

## 4. 下一步（mainline 路线）

1. 反汇编 `utpa2k` 的 `HAL_XC_DIP_CpatureOneFrame2`/`SetSourceInfo`/
   `SetWindow`/`SetOutputCapture`，记录 RIU 地址/寄存器写入；
2. 在 mainline 写 DIP 最小测试模块，尝试在已显示的 mainline DRM 画面上做
   DIP capture；
3. 同时逆向 `MI_DISP`/XC 输入源切换（HDMI RX -> VOP），这是捕获 HDMI3 的
   必要条件；
4. 完成后再补 MI_CAP 内存/回调层与用户接口。
