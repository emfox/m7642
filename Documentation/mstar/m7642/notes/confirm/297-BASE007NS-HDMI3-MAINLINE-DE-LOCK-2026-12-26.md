# 297 · 真实 HDMI3 盒子：mainline 首次 DE-stable（port0）

## 1. 结果

在 mainline #286、HDMI3 电视盒子连接、vendor vendor EDID
`Mstar_EDID_v1_3_1080p_4_0_0_0.bin` 下，依次执行：

1. 零初态 `Hal_HDMI_init` 1122 写序列（`hdmi_init_replay`，延迟 12 处）；
2. PM 差异 patch：`hdmi_pm_patch`（24 项，来自 Android 带盒子 PM
   `0x1f000000..0x1f022000` 与 trace 的差异）；
3. PHY 差异 patch：`hdmi_phy_patch2`（179 项，来自 Android 带盒子
   `0x1f6a0000..0x1f6c4000` 的 73728 个 16-bit 值和 trace 的差异）；
4. port0 写 vendor EDID，HPD high（HPD enable 保持 `0x800f`，mode=`0x7000`）。

结果：

```text
t1 en=0x0000800F mode=0x00007000 de0=0x00000024 de=1
t2 en=0x0000800F mode=0x00007000 de0=0x00000024 de=1
t3 en=0x0000800F mode=0x00007000 de0=0x00000024 de=1
t4 en=0x0000800F mode=0x00007000 de0=0x00000024 de=1
t5 en=0x0000800F mode=0x00007000 de0=0x00000024 de=1
alive
```

`0x1f2e20c0 bit5` 首次置位，`/sys/kernel/mstar_hdmi_rx/de_stable=1`，
TV 保持 alive。这是 **mainline 上首次在真实 HDMI3 盒子下锁到 DE**。

## 2. 数据/工具

```text
analysis/hdmi-tools/hdmi_init_replay
analysis/hdmi-tools/hdmi_pm_patch
analysis/hdmi-tools/hdmi_phy_patch2
analysis/hdmi-tools/hdmi_pm_patch.c
analysis/hdmi-tools/hdmi_phy_patch2.c
logs/android-hdmi-withbox-1f2e7000.raw
logs/phybox-r16-0.txt
logs/phybox-r16-1.txt
logs/phybox-r16-2.txt
logs/pmbox-r16-0.txt
logs/pmbox-r16-1.txt
logs/pmbox-r16-2.txt
```

Android 的 PHY 读取用 `probeRW16`/`r16` 分块，读取会导致 Android 重启，
但每次都输出了完整块（0/1/2 三块），可用于离线差异；之后不再做 Android
PHY 读取。PM 区读取也会触发重启，但三块数据完整。

## 3. 边界

- 初始化当前是 **手动 runtime replay**（`/tmp` 二进制），不是
  `mstar_hdmi_rx` 驱动内建；重启后需重新执行；
- 还未把 PM/PHY 差异和 `Hal_HDMI_init` 表集成进驱动；
- 还未读取 timing/AVI/VS/HDR packet、HDCP、SCDC；
- 还未实现 MStar `dtv_driver` / `MTGVSS` / `MTGVDECEX_HDMI` / `MI_CAP`
  视频帧捕获；
- 这证明真实 source 的 PHY/DE 通路可以打通，但全功能 HDMI RX 仍未完成。

## 4. 下一步

1. 把零初态 init + PM/PHY 差异表集成到 `mstar_hdmi_rx` 驱动初始化（模块/平台
   驱动化）；
2. 在 DE=1 基础上读取 HDMI RX timing/status packet，继续状态机；
3. 评估/移植 VSS/MI_CAP 视频捕获，并实现帧缓冲/用户接口；
4. 用 HDMI3 盒子做连续视频帧验收。
