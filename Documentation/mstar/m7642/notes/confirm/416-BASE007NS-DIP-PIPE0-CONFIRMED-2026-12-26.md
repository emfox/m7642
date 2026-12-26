# 416 · MI_CAP DIP pipe 选择确认（pipe0）

## 1. 参数位置

`HAL_XC_DIP_SetWinProperty` 的 pipe 不是 x1，而是栈参数（x29+216）。
此前 perf 在 HAL 入口看到的 x1=1 是其它参数，不能当作 pipe。

## 2. MDrv wrapper perf

在 Android 抓：

```text
MDrv_XC_DIP_SetWinProperty (0x172b14):
  x0=instance, x1=window_ptr, x2=0
MDrv_XC_DIP_CaptureOneFrame (0x172a38):
  x0=instance, x1=0
```

`MDrv_XC_DIP_SetWinProperty` 的 x2 是 pipe；`MDrv_XC_DIP_CaptureOneFrame`
的 w1 是 pipe。两者都是 **0**。

因此 MI_CAP 使用 **DIP pipe0**，mainline 驱动硬编码 pipe0 是正确的，
不是 pipe 选择错误。

## 3. pipe1 数据

- pipe1 DWIN 状态（global+20）全 0；
- 0x1f267000 active 窗口有 282 个非零，但本次捕获未使用 pipe1；
- 0x267000 数据与当前 pipe0 捕获路径无关。

## 4. 当前状态

TV mainline #304，`de=1`；DIP pipe0 配置正确，但仍无 DIP status/帧。
剩余缺口仍是 VOP/SC 显示输入和完整 MVOP/VOP 上下文。

goal active（revision 11）。
