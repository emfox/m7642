# 393 · DIP 函数流驱动镜像 #292 的安装与实测

## 1. 镜像

内核提交：

```text
f24bee9950c9 misc: mstar_hdmi_rx: add pipe0 DIP function-flow layer
```

构建：

```text
out/m7642-base007ns.img
md5 deb2c78a9b5abea387a03fc5d57fad4a
Linux #292 SMP PREEMPT Sat Dec 26 15:19:29 CST 2026
```

第一次 `ws.sh verify` 没有成功安装（等待 ADB 的窗口不足，仍启动旧 #290）。
电视经用户断电重启后进入 Android；确认 `sys.boot_completed=1` 后手动安装：

```text
adb push out/m7642-base007ns.img /data/local/tmp/our.img
md5 = deb2c78a9b5abea387a03fc5d57fad4a
su -p -c "mkdir -p /data/local/root/boot;
           cp /data/local/tmp/our.img /data/local/root/boot/our.img;
           sync; md5sum /data/local/root/boot/our.img"
md5 = deb2c78a9b5abea387a03fc5d57fad4a
su -p -c "sync; reboot recovery"
```

启动后确认：

```text
Linux #292
de_stable=1
hpd=1
hpd_enable=1
/sys/kernel/mstar_hdmi_rx/dip_capture 存在
```

## 2. driver 函数流实测

加载 `cma_probe`（CMA PA=0x9c100000）后，先执行既有硬件配置
（SCIP/时钟/SetBase0 双 CMA 基址/SetMiuSel），然后不再用外部脚本做
SWReset/Cpature2，而是写 sysfs `dip_capture`，由驱动内的
SetOutputCapture/SetMiuSel/WriteReqNum/SetWinProperty1/EnableIntr/ClearIntr/
SWReset/CpatureOneFrame 函数顺序执行：

```text
echo 1 > /sys/kernel/mstar_hdmi_rx/dip_capture
cat /sys/kernel/mstar_hdmi_rx/dip_capture
```

返回：

```text
0 0
```

即 last_status=0、当前 GetIntrStatus=0；CMA:

```text
nz32=0 len=1048576 pa=0x9c100000
```

de:

```text
de=1
```

测试后已恢复寄存器，`de2=1`。驱动函数流可正常执行、无 hang、未破坏
HPD/EDID/DE 通路，但仍无 DIP status/帧。

## 3. 说明

- 用户提醒 mainline 有 eMMC，需 `insmod mstar-fcie.ko` 才暴露块设备。
  本轮电视在 sysrq 重启后离线，恢复后进入 Android，因此最终走 ADB 安装；
  后续若停留在 mainline，将 insmod fcie 后挂载 p26 直接替换
  `/local/root/boot/our.img`。
- `dip_capture` 目前只调用已移植的函数；`HAL_XC_DIP_Init`、
  `HAL_XC_DIP_SetWindow`、`HAL_XC_DIP_SetWinProperty`、`SetBase0` 仍未接入，
  仍无 DIP 捕获帧。

## 4. 当前状态

- TV mainline #292，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- `dip_capture` sysfs 存在且函数流执行返回 `0 0`；
- 无 DIP 帧；goal 保持 active。

## 5. fcie/eMMC 验证

用户提醒 mainline initramfs 未自动加载 eMMC 驱动。实际执行：

```text
insmod /lib/modules/7.4.0+/mstar-fcie.ko
```

结果：

```text
mmc0: new high speed MMC card
mmcblk0: 29.1 GiB
26 partitions p1..p26
/dev/mmcblk0p1 ... p26
```

`de=1`、`hpd=1` 保持不变。后续若 TV 停在 mainline，可直接挂载 p26，
替换 `/local/root/boot/our.img`，无需先进入 Android。
