# 417 · HDMI 输入源切换缺口

## 1. 当前驱动

`drivers/misc/mstar_hdmi_rx.c` 当前包含：

- HDMI RX init table；
- HPD/EDID；
- DIP/SC/DWIN 窗口、时钟、CMA 基址和捕获函数。

**没有任何输入源切换代码**：没有调用 `MDrv_XC_SetIP1SignalSource`、
`MApi_XC_SetInputSource`、`MDrv_XC_DWIN_SetInputSource` 或
`MDrv_HDMI_AssignSourceSelect`。

## 2. 之前测试的来源

- Android MI_CAP 能抓到帧，是因为先用遥控器/TV UI 把输入源切到了 HDMI3；
- mainline 测试脚本只是把 Android HDMI3 时的 0x1f260000 SCIP 寄存器
  快照写进去，驱动本身不执行源选择；
- mainline 冷启动/复位后，输入源可能不是 HDMI3；DIP 没有 HDMI3 输入时，
  状态/CMA 自然为 0。

## 3. vendor 源选择入口

已定位：

```text
MDrv_XC_SetIP1SignalSource   0x18fca8
  -> Hal_SC_ip_set_input_source
MApi_XC_SetInputSource       0x1c21f8
MApi_XC_DIP_SetInputSource   0x11f5ec
MDrv_XC_DWIN_SetInputSource  0x170bb0
MDrv_HDMI_AssignSourceSelect 0x19a340
```

HDMI1/2/3 的 source 编码和 HDMI port 映射尚未最终确认；MStar 常见
HDMI1/2/3 可能是 0x10/0x11/0x12，但需用 TV UI 切源 trace 或 vendor
表确认。

## 4. 下一步

1. 确认 HDMI3 的 source ID 与 HDMI port 映射；
2. 在驱动初始化/DIP capture 前实现源选择（至少 IP1/SCIP 输入源）；
3. 再验证 DIP status/CMA；若仍无帧，继续 VOP/SC 显示输入栈。

当前 TV mainline #304，`de=1`，无 DIP 帧；goal active（revision 11）。
