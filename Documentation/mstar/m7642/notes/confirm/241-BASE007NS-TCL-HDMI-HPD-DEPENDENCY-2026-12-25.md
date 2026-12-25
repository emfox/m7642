# 241 · TCL mt9653 HDMI HPD/EDID 代码边界

下载并检查了 TCL mt9653 的 mt5870 HDMI 源码：

- `mdrv_hdmi.c`：
  - `Drv_HDMI_pullhpd` 控制 HPD GPIO 输出；
  - `Drv_HDMI_ReadEDID` / `WriteEDID` / `PROG_DDCRAM` 操作 DDC RAM；
  - 还有 HDCP、packet、SCDC 等完整状态机。
- `mtk_srccap_hdmirx.c`：
  - `mtk_hdmirx_ctrl_cable_detect_monitor_task`
  - 通过 `KDrv_HDMIRx_GetSCDCCableDetectFlag` 轮询 5V/cable detect；
  - 通过 V4L2 控制完成源端 HPD/EDID 交互。

`Drv_HDMI_pullhpd` 主要是 HPD 输出控制（TX 侧），RX 侧热插拔靠
`KDrv_HDMIRx_*` 和 5V/SCDC 轮询；核心 `KDrv` 实现不在公开包里。

因此目前拿到的是完整参考状态机，不是可直接加到 mainline 的最小 HPD 补丁。
mainline 现有 `mstar_hdmi_snapshot` 仍只恢复 3072 个寄存器，没有 HPD/EDID。

TV Android，full-cap su 可用。GPU route 和 HDMI 功能都仍未完成。
