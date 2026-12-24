# 28 · 2026-12-24 mstar-drm 写 GOP_MUX=0x81（Android normal 对齐）

> 状态：**驱动在初始化时把 `G_GOP_MUX` 写为 Android normal 的 `0x81`，并按该映射
> 写入 `OSD enable=0xF800`。** recovery 与 normal 两条路径显示均保持正常。
> 镜像 md5 `09e2e7812c8b418baeb5c08f46c64e7a`，kernel HEAD `d635c1f72185`；
> 测试后恢复 Env 并回到 stock Android 在线。

## 1. 内核改动（提交 `d635c1f72185`）

`mstar_gop_pipe_init()` 在活跃 GOP 的 `mstar_gop_init_gop_part()` 之后、OSD
enable 之前写入：

```text
0x1F2405F8 (GOP_MUX) = 0x81
```

然后执行 `mstar_gop_mux_trigger()`，再按新 map 调用 `mstar_gop_osd_mux_enable()`
（包括非活跃 GOP 的初始化后使能）。因此：

- map 0x81：mux0→GOP1、mux1→GOP0、mux2→GOP2，mux3/mux4 读回字段 0 → GOP0
- GOP0 匹配 mux1/3/4 → bits14/12/11
- GOP1 匹配 mux0 → bit15
- GOP2 匹配 mux2 → bit13
- 合计 `OSD enable=0xF800`

## 2. 寄存器调查（在板测试镜像）

- 写 `GOP_MUX=0x1249`（试图 5 个字段全 1）后读回 `0x0049`：该寄存器高位字段
  实际不可写/读回为 0，`0x42`/`0x81` 的高字段同样为 0；因此 mux3/mux4 总是
  匹配 GOP0（字段值 0），与 driver 当前 5 字段循环读回一致。
- `MDrv_GOP_SetVOPNBL(0)` 的两处目标寄存器当前值已经满足：
  - `0x1F26208C=0x0C80`（bit5=0）
  - `0x1F261EAC=0x0040`（bit6=1）
- `SetIPSel2SC` 对应 `0x1F260014=0x0808`，与 Android 运行态相同，无需改。
- `Mode1 0x1F26216C` 在 recovery 当前为 `0x0002`；手工写 `0xC2` 后显示无变化，
  随后已恢复 `0x02`。Mode1 的 0xC0 位是否由 driver 写入将在后续实现/验证，
  本轮先不冒险改。

## 3. 双路径验证

镜像：`out/m7642-disp-gop0win.img` md5
`09e2e7812c8b418baeb5c08f46c64e7a`（clean kernel `d635c1f72185`）。

recovery / GOP0（BCB recoverycmd）：

```text
mstar-drm: GOP instance 0 (2 GWIN)
osd: gop0 serves mux1/3/4 -> bits14/12/11
osd: gop1 serves mux0 -> bit15
osd: gop2 serves mux2 -> bit13
GOP_MUX = 0x0081
OSD     = 0xF800
```

相机帧 `logs/camera/mux81-recovery-20261224-0913.jpg`：fbcon 正常。

normal / GOP2（一次性 bootcmd）：

```text
mstar-drm: GOP instance 2 (1 GWIN)
osd: gop2 serves mux2 -> bit13
osd: gop0 serves mux1/3/4 -> bits14/12/11
osd: gop1 serves mux0 -> bit15
GOP_MUX = 0x0081
OSD     = 0xF800
```

相机帧 `logs/camera/mux81-normal-20261224-0914.jpg`：fbcon 正常；随后从测试
镜像写回 `tv-before-normal-736/752.bin`，powercycle 后 stock Android
`sys.boot_completed=1`。

## 4. 结论与下一步

GOP_MUX/OSD enable 已与 Android normal 数值对齐（0x81/0xF800），且 Linux
recovery（GOP0）和 normal（GOP2）都能显示。仍需补：

1. Mode1 0x1F26216C 的 0xC0（GOP0/mux1 Mode1 enable）及其触发/时序；
2. vendor `Ioctl_GOP_Init` 剩余步骤（RegDMA/DRAM/PerClientInit 等）；
3. 实际窗口创建/切换与 MI_OSD/HWC/AOSP 显示栈。
