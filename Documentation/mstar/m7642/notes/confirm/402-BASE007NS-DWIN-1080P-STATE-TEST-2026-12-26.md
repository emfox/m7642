# 402 · DWIN 1080p 窗口状态对照测试

## 1. 对照假设

Android 读到的 pipe0 DWIN 状态为 3840x2160：

```text
+0x02 = 0x0f00 (3840)
+0x06 = 0x0870 (2160)
```

而 mainline `mstar-drm` 上电模式是 1920x1080。DIP 是显示输出捕获，
因此用 Unicorn 以 1920x1080 的 x20 状态重跑 `Hal_SC_DWIN_sw_db`：

```text
+0x02 = 0x0780 (1920)
+0x06 = 0x0438 (1080)
```

结果只有 0x266988/0x266990 变化，其他 7 条写相同：

```text
0x266810=1, 0x266814=0x8002
0x266820=1, 0x266824=0x8002
0x266980=3, 0x266984=1,
0x26698c=1,
0x266988=0x0780, 0x266990=0x0438
```

## 2. 构建与安装

内核提交：

```text
8950c6b89a96 misc: mstar_hdmi_rx: use 1080p DWIN state for mainline display
```

镜像：

```text
md5 65dc0e24fc623f628fb43b7ddf1086d6
kernel #300 SMP PREEMPT Sat Dec 26 16:31:04 CST 2026
kernel git 8950c6b89a96 clean
```

按标准流程 preflight/boot-file 安装（fcie 等设备出现后 mount/bind）。

## 3. 实测

```text
dip_capture: 0 0
c40=0x8000 c44=0x04e0
cc0=0xbf48 cc4=0x84e0
266980=0x0003 266984=0x0001 266988=0x0780
26698c=0x0001 266990=0x0438
CMA 0x9c100000 first 8 words = 0
de=1
```

恢复后 `de2=1`。仍无 DIP status/帧。

## 4. 结论

DWIN 窗口源分辨率从 4K 改为 mainline 1080p 不是充分条件；
仍缺 `HAL_XC_DIP_SetWinProperty`、`HAL_XC_DIP_Init` 以及完整的
VOP/SC/DWIN 显示输入路径。

当前 TV mainline #300，`de=1`；goal active（revision 11）。
