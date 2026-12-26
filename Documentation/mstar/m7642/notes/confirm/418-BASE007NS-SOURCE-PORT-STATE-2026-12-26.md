# 418 · 源选择与 HDMI port 状态

## 1. 当前驱动

- `hpd_port` 默认 0；
- 有 `port` sysfs，但 `port_store()` 只设置 `hpd_port`，用于 HPD/EDID/`de_stable` 选择；
- 不设置 SCIP/IP1 输入源；
- 没有任何 `MDrv_XC_SetIP1SignalSource`/`MApi_XC_SetInputSource`/
  `MDrv_HDMI_AssignSourceSelect` 调用。

## 2. 当前 DE 状态

mainline #304：

```text
port0 de=1
port1 de=0
port2 de=0
port3 de=0
```

当前 HDMI RX port0 有 DE；HDMI3 是否映射到 port0 尚未确认。

## 3. 遥控器源切换

- 遥控器 key 列表没有 `HDMI3`（返回 key not found）；
- mainline 下按 INPUT 键 4 次，port0/1/2/3 的 DE 状态不变；
- Android TV UI 才能切源；mainline 没有该 UI。

因此不能依赖 MCU/遥控器在 mainline 下切源。

## 4. 需要补的源选择

vendor 中已定位：

```text
MDrv_XC_SetIP1SignalSource   0x18fca8 -> Hal_SC_ip_set_input_source
MApi_XC_SetInputSource       0x1c21f8
MApi_XC_DIP_SetInputSource   0x11f5ec
MDrv_XC_DWIN_SetInputSource  0x170bb0
MDrv_HDMI_AssignSourceSelect 0x19a340
```

HDMI3 的 source 编码/port 映射仍需确认（常见 HDMI1/2/3 可能为
0x10/0x11/0x12）。下一步先确认 HDMI3 source/port，再在驱动初始化中
实现源选择；当前 TV #304，`de=1`，无 DIP 帧。
