# 295 · HDMI3 真实盒子：HPD enable 修正、DE 仍未锁定；PHY 宽读风险

## 1. 驱动更新（mainline #286）

内核提交：

```text
b75e73819bde misc: mstar_hdmi_rx: add port/DE status and fix HPD enable
```

新增/修正：

- `/sys/kernel/mstar_hdmi_rx/port`：选择 port 0..3；
- `/sys/kernel/mstar_hdmi_rx/de_stable`：读取
  `0x1f2e20c0 + port*0x800` bit5；
- EDID 端口 base 改为 `{4, 8, 12, 0}`（utpa2k `.rodata` 表）；
- `hpd_enable`：true 保持低字节 `0x0f`，false 写 `0x00`；此前 true 写 0，
  会把 Android 基线 `0x800f` 的 HPD enable 清掉。show 按
  `(low & 0x0f) == 0x0f` 判断。

镜像：

```text
out/m7642-base007ns.img md5 da89c430e3d143da89797039727de174
Linux 7.4.0+ #286
```

## 2. HDMI3 盒子/端口反转

Android 带盒子基线：

```text
0x1f001c9c = 0x800f
0x1f001cd8 = 0x7000
port0 reg 0x1f020430 = 0x160
port1 reg 0x1f020630 = 0x124
port2 reg 0x1f020830 = 0x124
DE port0 0x1f2e20c0 = 0x1d24   bit5=1
DE port1/2 = 0x1d04           bit5=0
```

确认 HDMI3 物理输入对应 **port0/0x50**。mainline #286 上对 port0：

```text
vendor EDID 加载成功
hpd_enable=1 -> 0x800f 不变
HPD high -> mode bit12=1（0x5000，含 port2）
de0 = 0x1d0a (bit5=0)
```

仍无 DE-stable。此前执行零初态 `Hal_HDMI_init` 后 de 变成 `0x0004`，仍未锁定。

## 3. Android PHY 宽读导致重启

试图用 probeRW 分块读取 Android `0x1f600000..0x1f6c4000`（PHY/MAC 区）：

- 单次 0x10000 读取成功；
- 连续分块读取过程中 Android 两次 boot/uptime 归零，`phy_all.txt` 为空；
- 宽范围读取（尤其读后清/未映射/PHY 寄存器）不安全。

后续只能按 `Hal_HDMI_init` 的 **具体地址列表** 做 16-bit 定向读取/对照，禁止再
做 64KB 连续 dump。

## 4. 当前结论

- 真实 source 已接在 HDMI3，Android 能 DE lock，mainline 不能；
- HPD/EDID/HPD enable 修正本身不足以锁源；
- 仍缺 HDMI RX PHY/clock/电源/XC/DTV 输入路径初始化；
- 视频捕获还需要 `dtv_driver`/`MTGVSS`/`MTGVDECEX_HDMI` + `MI_CAP`；
- 目前 TV 为 mainline #286，HPD mode=0x5000（port0/2），TV alive，盒子保持连接。

## 5. 下一步

1. 用 `utpa2k` 的 `Hal_HDMI_init` 写地址列表做 Android/mainline 定向 16-bit
   对照，找 PHY/clock 差异；
2. 捕获 Android XC/clock/HDMI input routing 的最小相关寄存器；
3. 评估 `MI_CAP`/VSS 视频捕获子集；
4. 继续避免宽范围 PHY probe 和 snapshot 全量 replay。
