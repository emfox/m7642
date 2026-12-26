# 291 · mainline HDMI RX HPD/EDID 原型内核模块验证

## 1. 模块

路径：

```text
m7642-build/analysis/hdmi-rx/mstar_hdmi_rx.c
m7642-build/analysis/hdmi-rx/Makefile
m7642-build/analysis/hdmi-rx/mstar_hdmi_rx.ko
```

编译方式：针对当前 `linux-full` 构建树 out-of-tree：

```text
make -C kernel/linux-full O=work/base007ns/build M=analysis/hdmi-rx \
     ARCH=arm64 CROSS_COMPILE=... modules
vermagic=7.4.0+ SMP preempt mod_unload aarch64
```

模块功能（原型）：

- `ioremap(0x1f000000, 0x1000000)`，访问 MStar RIU/HDMI RX 寄存器；
- `/sys/kernel/mstar_hdmi_rx/hpd_enable`：读写 HPD enable（`0x1f001c9c`）；
- `/sys/kernel/mstar_hdmi_rx/hpd`：读写 port 0（HDMI port 0x50）的 HPD
  high/low（`0x1f001cd8` 与 `0x1f020430`）；
- `/sys/kernel/mstar_hdmi_rx/edid`：256 字节 bin attribute；
  - 写入时按 `HAL_HDMI_LoadEDIDNewMode` 握手写 EDID RAM；
  - 读取时按 `HAL_HDMI_ReadEDIDNewMode` 握手读回。

## 2. 实测结果

在 mainline #280 上：

```text
insmod /tmp/mstar_hdmi_rx.ko
insmod_rc=0
/sys/kernel/mstar_hdmi_rx/:
  edid (256)
  hpd
  hpd_enable
```

HPD sysfs：

```text
echo 1 > hpd_enable   # writes low byte 0 at 0x1f001c9c
echo 1 > hpd          # sets port50 bit5 + HPD mode bit12
cat hpd_enable -> 1
cat hpd -> 1
```

EDID sysfs（256 字节测试 pattern，host md5
`9c898d86cbed7662405b447434a6a05b`）：

```text
cat /tmp/edid.bin > /sys/kernel/mstar_hdmi_rx/edid
write_rc=0
cat /sys/kernel/mstar_hdmi_rx/edid > /tmp/got3.bin
read_rc=0
md5 /tmp/edid.bin /tmp/got3.bin = 9c898d86cbed7662405b447434a6a05b
```

TV 保持 alive（mainline #280）。此前 sysfs write 使用 `copy_from_user`
导致 EFAULT，已修正为 `memcpy`（sysfs bin attribute 参数为内核缓冲）。

## 3. 当前边界

- 仅 HPD/EDID 寄存器路径已验证为 kernel module；
- 还没有真实 HDMI source 端到端验证（HPD 外部 5V/SCDC/DDC 从机、EDID 读取方）；
- 还没有 HDMI RX PHY/MAC 状态机、packet/timing、HDCP；
- 还没有视频输入捕获/V4L2/DRM 输出；
- 还没有把模块整理为 in-tree platform 驱动、电源/时钟管理；
- snapshot 全量恢复导致 TV 失联的根因仍未定位；后续避免该方式。

## 4. 下一步

1. 为模块加入真实 HDMI source 下的 HPD/EDID 端到端测试；
2. 把 `mstar_hdmi_rx` 升级为 in-tree 驱动（平台设备/时钟/电源/DTS）；
3. 从 `utpa2k` 的 `HDMIRx`/`HDMI_IF_Initialize`/`HDMIRxIoctl` 和 TCL
   `mtk_srccap_hdmirx` 提取状态机、timing/packet 查询；
4. 设计并实现视频输入捕获通路，再进行 full HDMI RX 验收。
