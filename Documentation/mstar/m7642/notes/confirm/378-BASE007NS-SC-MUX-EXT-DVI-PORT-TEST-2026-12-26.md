# 378 · SC mux 字段、EXT 0xdf30 输入端口与 mainline 测试

## 1. mainline 现状复核

- mainline 只有 `drivers/misc/mstar_hdmi_rx.c`（HPD/EDID/init/PHY/DE）和
  `drivers/gpu/drm/sysfb/mstar_drm.c` 简单 framebuffer；
- 无 MStar VOP/SC/XC 显示/输入驱动，无 MI_DISP/VSS/MI_CAP；
- 真实 HDMI3 盒子上 `DE-stable=1`，说明 HDMI RX PHY/MAC 已收到并锁定
  视频；
- DIP/MI_CAP 是**显示输出捕获**路径，需要先把 HDMI3 接到 VOP/XC，或
  重写 VSS；当前 mainline 没有这条输入路由。

## 2. SC mux setter 字段确认

`Hal_SC_mux_set_dipwin_ip_mux`（0x222f20）：

```text
0x1f205c08 = (old & 0x0f) | ((w1 & 0x0f) << 4)
0x1f201764 = (old & ~0x3c) | ((w2 & 0x0f) << 2)
```

`Hal_SC_mux_set_mainwin_ip_mux`（0x222b40）：

```text
0x1f205c04 = (old & 0x0f) | ((w1 & 0x0f) << 4)
0x1f201754 = (old & ~0x3c) | ((w2 & 0x0f) << 2)
```

因此 mainline 写的：

```text
0x1f205c08=0x77
0x1f201764=0x11c
0x1f205c04=0x610
0x1f201754=0x4
```

对应：

```text
DIP win: w1=7 (HDMI3 source id), w2=7
main win: w1=1, w2=1
```

字段本身与 Android 值一致。

## 3. MHal_XC_SetDviMux 的 EXT 0xdf30

`MHal_XC_SetDviMux`（0x2229b0）调用：

```text
MHal_XC_EXT_W2BYTEMSK(priv, 0xdf30, port, 0x3)
MHal_XC_EXT_W2BYTEMSK(priv, 0xdf30, port<<2, 0xc)
```

`MHal_XC_EXT_W2BYTEMSK` 的寻址路径：

```text
(0x330000 + 0xdf30) = 0x33df30
2 * 0x33df30 = 0x67be60
EXT/RIU 基址 0x1f000000
=> 物理寄存器 0x1f67be60
```

对 HDMI3/port=3：

```text
0x1f67be60 低 6 位 = port | (port<<2) = 3 | 0xc = 0x0f
```

此前 mainline 所有 DIP/SC 脚本均未写该寄存器。

## 4. mainline 测试

在完整脚本（HDMI3 DVI/SC mux + 0x1f2669f0 bit0x8000 +
0x1f266c08=0x700 + 0x1f2669b8=0x800 + SetOutputCapture 0x1f261f5c bit0x800
/0x1f2669fc bit0x8000 + EnableIntr 0x1f266c20 + ClearIntr 0x1f266c24 +
SWReset + 触发 0x1f267c14=2 + 100×轮询 0x1f240664）中追加：

```text
old = devmem 0x1f67be60 16
new = (old & ~0x3f) | 0x0f
devmem 0x1f67be60 16 new
```

结果：

```text
poll1..poll100 = 0x00000000
CMA_AFTER nz32 = 0
DIP_STATE 0x1f242c30..c90 = 0
0x1f2669b8 = 0x800
0x1f266c0c = 0x110
0x1f26780c = 0x110
de_stable = 1
```

已恢复 `0x1f67be60` 及所有其他旧值，`de=1`，无 hang。

## 5. 结论

- SC mux 字段、input port 寄存器已确认并补写；
- 仍无 DIP 状态/CMA 帧，说明还需要：
  1. DIP pipe/clock/初始化；
  2. mainline 显示/输入路由（MI_DISP/XC/VOP）或 VSS；
  3. DIP capture stream/窗口/DMA 完整序列；
- mainline 当前没有 VOP/SC/XC 驱动，不能仅靠 DIP 寄存器位把 HDMI3
  显示输出接通；
- 需要继续逆向 MI_DISP/XC 输入路由，或在 mainline 实现最小 VOP/XC
  输入路径；同时继续提取 DIP pipe 初始化。

## 6. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧；
- HDMI RX `DE-stable=1`，HPD/EDID/PHY/MAC 接收锁定已成立。
