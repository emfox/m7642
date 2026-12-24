# 33 · 2026-12-24 GOP_INT 掩码对齐与 0x1F240424 bit1 归因

> **⚠ 2026-12-24 10:58 纠错：** 本文“双路径正常/CTRL0=0x4018 对齐成功”的结论是错的，
> 当时把相机平均亮度当成显示成功，实际是黑屏+环境反光。必须保持 `DISP_EN` 置位
> （GOP0 CTRL0=0xC018），并用 fbcon 文字视觉判据；详见
> [34-MSTAR-DRM-BLACK-SCREEN-REGRESSION-2026-12-24.md](34-MSTAR-DRM-BLACK-SCREEN-REGRESSION-2026-12-24.md)。


> 状态：**`GOP_INT` 的 VSYNC 掩码按 Android normal 置 bit1、清 bit0；
> `0x1F240424` bit1 经 devmem 写入验证为只读状态位，不是驱动漏写。**
> 最终镜像 md5 `ac6fbefad7a0e36cde8ba6531f9c4bcb`，kernel HEAD `9f4f63c6a6f4`；
> recovery/normal 双路径显示正常，测试后已回 stock Android 在线。

## 1. GOP_INT 掩码（提交 `9f4f63c6a6f4`）

`mstar_gop_pipe_init()` 把 G_INT 写改为：

```c
/* clear VS0 mask bit0, set VS1 mask bit1 (Android normal low byte 0xBA) */
gop_set16(g, g->bank_global, G_INT, G_INT_VS_EN, BIT(0) | BIT(1));
```

`G_INT`（物理 `0x1F240420`）在 recovery/GOP0 读回 `0x01BA`，低字节
`0xBA` 与 Android normal 一致（bit14/bit0 会随帧/中断状态变化）。

## 2. 0x1F240424 bit1 是只读状态位

Android normal dump 中 `0x1F240424=0x0806`，Linux 读回 `0x0804`。在测试镜像
里直接写：

```sh
devmem 0x1F240424 16 0x0806
devmem 0x1F240424 16        # 仍为 0x0804
```

bit1 不可写；normal/GOP2 下读回 `0x0004`，recovery/GOP0 下 `0x0804`
（bit11 也随状态变化），说明该寄存器高位/bit1 是硬件只读状态，而不是
driver 漏掉的可配置项。之前临时加的 `base+0x24` 写已删除（无意义的写）。

## 3. 最终差异状态

相对 note32 的 8 处差异，本轮之后：

- `0x1F240420`：低字节现为 `0xBA`（GOP_INT 的 bit0 清零、bit1 置 1），bit14 是
  帧动态位；不再是配置差异。
- `0x1F240424`：bit1 只读，bit11 动态；归因为硬件状态，不是 driver 差异。
- 剩余 6 处仍为有意/动态差异：
  - `MIU_SEL` bit12 = AFBC（线性 CMA 不启用）
  - `W_WIN_PRIO`（Linux 默认 overlay zpos=1）
  - `0x1F2404FC` bit11 硬件读回不保留
  - `W_RBLK`（各自 framebuffer 地址）
  - primary `W_ALPHA` bit15（XRGB 不启用 pixel alpha）

即没有未解释的可配置寄存器差异。

## 4. 板级验证

镜像：`out/m7642-disp-gop0win.img` md5
`ac6fbefad7a0e36cde8ba6531f9c4bcb`（clean kernel `9f4f63c6a6f4`）。

recovery / GOP0：

```text
0x1F240420 = 0x01BA (low 0xBA)
0x1F240424 = 0x0804 (bit1 read-only)
CTRL0=0x4018, 0x4A0=0x4000, 0x4EC=0x8123, 0x4FC=0x03FF, W_CTRL0=0x4051
```

相机帧 `logs/camera/intmask2-recovery-20261224-0947.jpg`，bright=139873，
fbcon 正常。

normal / GOP2：

```text
GOP instance 2 (1 GWIN)
0x1F240420 = 0x00BB (sample; low bit0 may reflect status)
0x1F240424 = 0x0004
CTRL0=0x4018
```

相机帧 `logs/camera/intmask2-normal-20261224-0948.jpg`，bright=138943，
fbcon 正常。随后恢复 Env 并 powercycle 回 stock Android，
`sys.boot_completed=1`。

当前 p26 即该镜像，GOP0/GOP2 寄存器配置已完成；剩余是 vendor RegDMA/
PerClientInit 完整子序列、窗口/图层动态创建与 MI_OSD/HWC/AOSP 显示栈。
