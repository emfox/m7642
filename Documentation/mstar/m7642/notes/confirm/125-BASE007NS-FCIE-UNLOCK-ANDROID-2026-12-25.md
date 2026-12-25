# 125 · FCIE 模块解锁 p8/BCB：Android 恢复，bootcmd 测试重新确认有效

发现 base007 配置：

```text
CONFIG_MMC=y
CONFIG_MMC_BLOCK=y
CONFIG_MMC_MSTAR_FCIE=m
```

initramfs 中有 `/lib/modules/7.4.0+/mstar-fcie.ko`，但未自动加载。
insmod 后 `/dev/mmcblk0p1..p26` 全部出现。

## p8 真实内容

加载 FCIE 后读 `/dev/mmcblk0p8`：

```text
ANDROID! kernel_size=0x00fa0008
md5=21ce607faa63aa6898bd7c690b6d14d7
```

说明 p8 实际是之前写入的 bootslot 镜像，而不是 stock；之前无 block
device 时对 `/dev/mmcblk0p8` 的“stock 恢复”只创建了普通文件，未写 eMMC。
这同时确认之前的 bootcmd/p8 正常路径测试（GPU/DSP2/HDMI）确实走了 p8
bootslot，不是 p26 recovery。

## 恢复 stock p8 并进入 Android

通过 FCIE block device 写入 stock p8 备份（md5
`6272b10dcaf5e9efa40491d87f2c1289`），回读一致；powercycle 后 TV 成功
进入 Android（`sys.boot_completed=1`）。p6 BCB 内容确认为全 0。

## 候选测试

随后从 Android 通过 `ws.sh verify` 安装 `93f8dd40c72a`（power_on 后清
`POWER_CHANGED_ALL`，镜像 md5 `4339bc47140fb0ee06d975496265639b`）：
SSH 曾可用一次，随后 TV ping down/SSH no route。候选结果尚未得到；
需要摄像头/串口确认是候选冻结、standby 还是网络路径问题。

当前 TV 状态不可达；p8 stock；go2rtc/摄像头可用。
