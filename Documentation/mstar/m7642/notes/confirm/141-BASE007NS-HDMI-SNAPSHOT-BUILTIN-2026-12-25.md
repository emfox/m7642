# 141 · HDMI RX snapshot 改为内核 built-in initcall 并在 #104 上自动执行

把 `mstar_hdmi_snapshot.c` 加入内核树：

```text
drivers/gpu/drm/sysfb/mstar_hdmi_snapshot.c
drivers/gpu/drm/sysfb/Makefile: obj-$(CONFIG_DRM_MSTAR) += mstar_hdmi_snapshot.o
```

用 `late_initcall(mstar_hdmi_snapshot_init)` 在启动时 ioremap
`0x1f2e7000..+0x3000` 并写回 Android 的 3072 个 HDMI RX 寄存器快照。
内核提交 `e842a8475fa0`，镜像 md5
`c95214db1436de420952eb0359d9da70`。

通过 `ws.sh verify` 从 Android 上机，SSH 读到：

```text
Linux version 7.4.0+ #104 ...
[0.734884] mstar_hdmi_snapshot: 3072 HDMI RX regs restored
hdmi7000=0x00000000 hdmi7004=0x00000000 hdmi7008=0x00000100
```

说明不需要手工 insmod/用户态 hdmi_restore，内核启动已自动建立 HDMI RX
寄存器状态；相比之前 mainline 全 0，已有 3056/3072 寄存器与 Android
快照一致。

仍然只是 bring-up：快照不是可维护的 `Hal_HDMI_init`/PHY/MAC 实现，且
HPD/EDID/DDC、HDMI RX 中断/输入数据通路均未实现。下一步应以快照为参照
继续移植真正初始化序列和输入通路，而不是把快照当完整 HDMI 驱动。

当前 TV mainline #104，p8 stock；go2rtc/摄像头可用。
