# 239 · TCL mt9653 公开源码中的 HDMI RX 驱动

`TCLOpenSource/mt9653` 5.4.190 源码包含 mt5870 的 MStar HDMI RX 驱动：

```text
drivers/media/platform/mtk-srccap/mt5870/utp/drv/hdmirx/mdrv_hdmi.c
drivers/media/platform/mtk-srccap/mt5870/utp/drv/hdmirx/include/drv_HDMI.h
drivers/media/platform/mtk-srccap/mt5870/utp/drv/hdmirx/include/drvXC_HDMI_Internal.h
drivers/media/platform/mtk-srccap/mt5870/mtk-srccap-hdmirx/mtk_srccap_hdmirx.c
```

它能作为 HDMI RX 移植参考（比 vendor `utpa2k.ko` 的 4.9 反汇编更可读），
但它是完整状态机，含 `KDrv_HDMIRx_StablePolling` 轮询任务、packet/EDID/HDCP
等，不是简单 HPD 注册；需要一起移植底层 KDrv/XC 驱动。

同平台 M7332 GPU 的 platform 初始化代码没有在这个公开包里找到
（只有 DT 节点和通用 Mali/MTK 代码），所以 GPU IRQ route 仍无公开源码可对。

TV 当前 Android；full-cap su 可用。
