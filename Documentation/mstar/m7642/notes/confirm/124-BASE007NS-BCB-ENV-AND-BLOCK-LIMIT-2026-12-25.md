# 124 · mboot 环境确认：bootcmd/recoverycmd 与 BCB 清除限制

主机保存的 mboot 环境（`m7642-build/ref/emmcboot/env-primary.bin`）：

```text
bootcmd     = mmc read.p 0x23000000 dtb 0x00100000;
              mmc read.p 0x25000000 boot 0x02000000;
              bootm 0x25000000
recoverycmd = mmc read.p 0x23000000 dtb 0x00100000;
              mmc read.p 0x25000000 recovery 0x02000000;
              bootm 0x25000000
```

即正常路径确实加载 p8 `boot`，recovery 路径加载 p26 `recovery`。
当前 TV 每次仍进 #72 recovery，说明 BCB/misc 仍指向 recovery；而
`recoverycmd` 本身不含 `mmc erase.p misc`。

当前 mainline #72 的限制：

- `/proc/devices` 有 179 mmc，但 `/proc/partitions` 无 mmcblk、`/sys/class/block`
  为空；
- `/dev/mmcblk0p6` 不存在；之前写的是误创建的普通文件；
- `mknod /tmp/p6 b 179 6` 后 dd 报 ENXIO，说明该内核没有注册 mmc block
  device；
- U-Boot Ctrl-C 尝试没有出现 prompt。

因此 mainline 当前无法写 misc/BCB，也无法从该状态恢复 Android；需要从
U-Boot、厂方 recovery/rescue 或 USB 救援路径清 BCB。bootcmd 正常路径
测试在这些限制解除前继续无效。p8 仍是 stock；go2rtc/摄像头可用。
