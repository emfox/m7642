# 27 · 2026-12-24 对全部 GOP 实例启用其 OSD mux 位（OSD=0xF800）

> 状态：**`mstar_gop_osd_mux_enable()` 现在遍历 GOP_MUX 的全部 5 个字段，并且对
> 非活跃 GOP 也执行 SetGOPEnable2SC 对应的 OSD enable 位设置。** recovery 与
> normal 两条路径上 `OSD enable=0xF800`，与 Android normal 运行态一致；
> 窗口仍未启用非活跃 GOP 的窗口，`GOP_MUX` 保持 bootloader 值 0x42（Android
> normal 为 0x81，下一步再处理）。两条路径显示均正常。

## 1. 内核改动（提交 `216db07cc77f`）

- `mstar_gop_osd_mux_enable()` 的 mux 循环从 `mux < 3` 改成 `mux < 5`，覆盖
  GOP_MUX 的 5 个 3-bit 字段；此前 mux3/mux4（bits12/11）靠 bootloader 残留。
- `mstar_gop_init_inactive()` 在初始化每个非活跃 GOP 后调用
  `mstar_gop_osd_mux_enable(&tmp)`，即模拟 Android `Ioctl_GOP_Init` 中每个
  GOP 的 `SetGOPEnable2SC`，把该实例映射到的全部 OSD mux 位打开。
- 不修改 GOP_MUX，不启用任何窗口（非活跃 GOP 只有 global init/clock/
  pixel-base，window0/1 仍 disabled）。

## 2. 寄存器映射说明

- 5 个 mux 的 OSD enable 位：mux0..4 → `0x1F260018` bits 15..11。
- recovery 当前 `GOP_MUX=0x42` 的字段：mux0→GOP2、mux1→GOP0、mux2→GOP1、
  mux3/4→GOP0；因此全部 GOP 的匹配位为：
  GOP0→bits14/12/11，GOP1→bit13，GOP2→bit15，合计 `0xF800`。
- normal 当前 `GOP_MUX=0x42` 同样成立（活跃 GOP2 自身已置 bit15）。
- Android normal 的 `GOP_MUX=0x81` 映射为 mux0→GOP1、mux1→GOP0、mux2→GOP2、
  mux3/4→GOP0，OSD 同样为 `0xF800`；也就是 OSD 数值先对齐，但 GOP_MUX
  字段差异仍未闭合。

## 3. 板级验证

镜像：`out/m7642-disp-gop0win.img` md5
`46c89af64ceea4798e2ac7a5b6d2d9dc`（clean kernel `216db07cc77f`）。

recovery / GOP0：

```text
GOP instance 0 (2 GWIN)
osd: gop0 serves mux1, raised bit14
osd: gop0 serves mux3, raised bit12
osd: gop0 serves mux4, raised bit11
osd: gop1 serves mux2, raised bit13
osd: gop2 serves mux0, raised bit15
0x1F260018 (OSD enable) = 0xF800
0x1F2405F8 (GOP_MUX)    = 0x0042
```

相机帧 `logs/camera/osdall-recovery-20261224-0904.jpg`：fbcon 显示正常。

normal / GOP2（一次性 bootcmd 冷启）：

```text
GOP instance 2 (1 GWIN)
osd: gop2 serves mux0, raised bit15
...
GOP0 inactive instance initialised
GOP1 inactive instance initialised
0x1F260018 = 0xF800
0x1F2405F8 = 0x0042
```

相机帧 `logs/camera/osdall-normal-20261224-0905.jpg`：fbcon 正常。
随后从测试镜像写回 `tv-before-normal-736/752.bin` 并 powercycle 回 stock
Android，`sys.boot_completed=1`。

## 4. 下一步

- 在研究清楚 panel 实际使用的 mux 前，不贸然把 `GOP_MUX` 从 bootloader 的
  0x42 改成 Android normal 的 0x81；后续要配合 window enable/SC/OSD 路径一起验证。
- 补完整 vendor `Ioctl_GOP_Init`：PerClientInit/RegDMA、SetVOPNBL、DRAM 地址、
  Mode1/SC 连接寄存器（0x1F260014 等），以及 `SI/OS` 窗口创建动作。
