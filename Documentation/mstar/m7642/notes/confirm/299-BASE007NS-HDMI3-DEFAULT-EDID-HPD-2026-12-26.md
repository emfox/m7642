# 299 · HDMI RX 自动 init + 默认 EDID + HPD 边沿（#290）

## 1. 实现

新增：

```text
drivers/misc/mstar_hdmi_rx_default_edid.h
```

内容为 TV 的 `Mstar_EDID_v1_3_1080p_4_0_0_0.bin` 256 字节，md5
`f489189a275fce915fd5de0e68ab0451`。

驱动 `mstar_hdmi_rx_init()` 在自动 1325 项 init 序列后：

1. 把默认 EDID 装入 `edid_buf`；
2. HPD low；
3. 调用 `edid_load()` 写入 EDID RAM；
4. HPD high，给 source 一个干净 HPD 边沿；
5. 创建 sysfs。

内核提交：

```text
c8440ac12d36 misc: mstar_hdmi_rx: load default EDID and toggle HPD at probe
```

## 2. 实测

镜像：

```text
out/m7642-base007ns.img md5 59834ea5c21b7722264facb9a384a0f1
Linux 7.4.0+ #290
```

启动后无需手工操作：

```text
en=0x0000800F mode=0x00007000
de0=0x00000024
de_stable=1
```

通过 sysfs 读回 EDID：

```text
md5 /tmp/e.bin = f489189a275fce915fd5de0e68ab0451
```

即与 TV 原 vendor EDID 一致。真实 HDMI3 电视盒子保持连接，TV 保持 alive。

## 3. 当前状态

- 自动 HPD/EDID/PHY/PM 初始化 + 默认 EDID 完成；
- 真实 HDMI3 盒子在 mainline 启动时自动 DE-stable；
- 仍无 HDMI RX timing/AVI/VS/HDR packet、HDCP/SCDC 读取；
- 仍无 `dtv_driver`/`MTGVSS`/`MTGVDECEX_HDMI`/`MI_CAP` 视频帧捕获；
- 全功能 HDMI RX 仍未完成。
