# 123 · BCB 从未真正清除；mainline 无 block device；U-Boot 介入未成功

## 1. 关键错误

之前从 mainline 执行：

```text
dd if=/dev/zero of=/dev/mmcblk0p6 bs=1 count=64
```

当时 `/dev/mmcblk0p6` 并不存在，dd 在 `/dev` 创建了一个 64 字节的普通
文件，而不是写 eMMC。当前 mainline #72：

```text
/proc/version: 7.4.0+ #72
/dev/mmcblk*: No such file or directory
/sys/class/block: 空
/proc/partitions: 无 mmcblk 行
/proc/devices: 仅有 179 mmc
```

`mknod /tmp/p6 b 179 6` 后 dd 报 `No such device or address`（ENXIO），
说明该内核未注册 mmc block device。

结论：**BCB 一直没有被清除**。TV 仍应走 recoverycmd -> p26 #72；之前
基于 Boot 槽/p8 的“正常 bootcmd 路径”测试（GPU/DSP2/HDMI）可能都
启动了 p26 #72，而不是 p8 bootslot，因此结论需要重新验证。

## 2. U-Boot 尝试

冷启动时通过 ESP32 UART 发送 Ctrl-C 试图进入 U-Boot；串口只返回控制
字符，没有出现 `=>` 提示，因此没有执行任何 U-Boot 命令、没有修改
bootcmd/env/misc。已停止该方向，不重复尝试。

## 3. 当前

TV 可能在最后一次 powercycle 后处于不可达/待机；p8 仍为 stock；
go2rtc/摄像头可用。下一步需要先恢复 Android（或从 Android/recovery
正确清 BCB），然后才能做真正的 bootcmd 路径验证。
