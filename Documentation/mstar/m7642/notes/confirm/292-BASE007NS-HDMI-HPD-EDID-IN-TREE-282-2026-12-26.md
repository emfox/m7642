# 292 · HDMI RX HPD/EDID 原型进入 mainline 树内（#282）

## 1. 树内实现

新增：

```text
drivers/misc/mstar_hdmi_rx.c
drivers/misc/Kconfig       CONFIG_MSTAR_HDMI_RX
drivers/misc/Makefile
```

内核提交：

```text
c9d1f5b6aeb6 misc: add MStar M7642 HDMI RX HPD/EDID prototype
```

当前构建 workspace 配置：

```text
work/base007ns/ws.conf:
  CONFIG_MSTAR_HDMI_RX=y
```

模块仍然是原型：

- `ioremap(0x1f000000, 0x1000000)`；
- sysfs：`hpd_enable`、`hpd`、`edid`（256-byte bin attr）；
- 尚无 clocks/power/DT platform、视频捕获、HDMI 状态机；硬编码基址只用于
  bring-up 验证。

## 2. 镜像与实测

构建产物：

```text
out/m7642-base007ns.img md5 3d58de84b96be3416cf0d332a30a5c1a
kernel git: 4903c391f9dc DIRTY(3 files) at build time
```

安装后的内核：

```text
Linux 7.4.0+ #282 SMP PREEMPT Sat Dec 26 09:10:35 CST 2026
```

启动后无需 insmod，直接存在：

```text
/sys/kernel/mstar_hdmi_rx/edid
/sys/kernel/mstar_hdmi_rx/hpd
/sys/kernel/mstar_hdmi_rx/hpd_enable
```

实测：

```text
echo 1 > hpd_enable
echo 1 > hpd
hpd_en=1 hpd=1
cat edid_pattern.bin > edid; write_rc=0
cat edid > got.bin; read_rc=0
md5(edid) = 9c898d86cbed7662405b447434a6a05b
md5(got)  = 9c898d86cbed7662405b447434a6a05b
```

TV 保持 alive（mainline #282）。这验证了树内 HPD/EDID 原型与 out-of-tree
模块结果一致。

## 3. 仍未完成

- 真实 HDMI source 下的 HPD/5V/SCDC/DDC 端到端；
- HDMI RX PHY/MAC 状态机、signal lock、AVI/VS/HDR packet、EDID/HDCP
  从机完整协议；
- 视频输入捕获、V4L2/DRM/MI 输出通路；
- in-tree 驱动的平台设备/时钟/电源/reset；
- snapshot 全量恢复导致 TV 失联的根因。

## 4. 下一步

继续从 `utpa2k` 的 `HDMIRxOpen`/`HDMIRxIoctl`/`HDMI_IF_Initialize` 及
`MDrv_HDMI_GetStatus`/`GetTimingInfo` 提取 HDMI RX 状态机，并在真实
HDMI source 可用时接入测试；视频捕获路径需要另查 MStar 的 HDMI 输入
数据通路（不能把历史 DIP OP_CAPTURE 试验当成 HDMI RX 捕获）。
