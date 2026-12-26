# 298 · HDMI RX 自动 PHY/PM 初始化：#288 启动即 DE-stable

## 1. 实现

新增/更新：

```text
drivers/misc/mstar_hdmi_rx.c
drivers/misc/mstar_hdmi_rx_init_table.h
```

`mstar_hdmi_rx_init_table.h` 由三部分合并：

```text
1122 项 Hal_HDMI_init 零初态序列（带 12 个延迟位置）
  24 项 PM 差异（Android 带盒子）
 179 项 PHY 差异（Android 带盒子）
= 1325 项 16-bit 写
```

驱动 `mstar_hdmi_rx_init()` 在 `ioremap()` 后执行 `hdmi_rx_apply_init()`；
同时新增 `/sys/kernel/mstar_hdmi_rx/init` 写属性用于复测。

内核提交：

```text
ebba0dac6aef misc: mstar_hdmi_rx: apply recovered PHY/PM init at probe
```

## 2. 镜像与实测

构建镜像：

```text
out/m7642-base007ns.img md5 a048f9ffd8fce5411edc5048a9929913
Linux 7.4.0+ #288
```

TV 启动后（无需手工运行 `/tmp/hdmi_init_replay`、无需写 EDID/HPD）：

```text
t1 en=0x0000800F mode=0x00007000 de0=0x00000024 de=1
t2 en=0x0000800F mode=0x00007000 de0=0x00000024 de=1
t3 en=0x0000800F mode=0x00007000 de0=0x00000024 de=1
alive
```

即 **HDMI3 真实盒子在 mainline 启动时自动实现 port0 DE-stable**。
`0x1f2e20c0=0x24`（bit5=1），`de_stable=1`；TV 保持 alive。

## 3. 当前状态

- 自动 init 表已内建；重启后仍成立；
- 仍保留 HPD/EDID/port/de_stable/init sysfs；
- **EDID** 仍通过 sysfs 写入；当前自动 init 未内置默认 EDID（DE 仍成立）；
- 尚未读取 timing/AVI/VS/HDR packet、HDCP、SCDC；
- 尚未实现 `dtv_driver` 的 `MTGVSS`/`MTGVDECEX_HDMI`/`MI_CAP` 视频帧捕获；
- **全功能 HDMI RX 仍未完成**。

## 4. 下一步

1. 在 DE=1 基础上读取 HDMI RX timing/status/infoframe，完善状态机；
2. 将 vendor EDID 作为默认/固件加载，完善 DDC/EDID 端到端；
3. 实现/移植 `MTGVSS`/`MI_CAP` 视频帧捕获与用户接口；
4. 用 HDMI3 盒子验证连续视频帧。
