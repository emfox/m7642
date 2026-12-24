# 31 · 2026-12-24 活跃 GOP 进一步对齐 Android normal（CTRL0/额外寄存器/primary blending）

> **⚠ 2026-12-24 10:58 纠错：** 本文“双路径正常/CTRL0=0x4018 对齐成功”的结论是错的，
> 当时把相机平均亮度当成显示成功，实际是黑屏+环境反光。必须保持 `DISP_EN` 置位
> （GOP0 CTRL0=0xC018），并用 fbcon 文字视觉判据；详见
> [34-MSTAR-DRM-BLACK-SCREEN-REGRESSION-2026-12-24.md](34-MSTAR-DRM-BLACK-SCREEN-REGRESSION-2026-12-24.md)。


> 状态：**活跃 GOP 的 CTRL0 bit15、`0x4A0/0x4EC` 与 primary `W_CTRL0` 按 Android
> normal dump 对齐；CTRL0 现为 `0x4018`、primary `W_CTRL0=0x4051`。**
> recovery（GOP0）和 normal（GOP2）均显示正常。镜像 md5
> `084ed3d5a4c0ccd1486cbcf906193076`，kernel HEAD `18743356f1c0`。

## 1. 与 Android normal GOP0 dump 的差异对照

用 `logs/linux-gop-dump-current.txt`（devmem 连续读 0x1F240400..0x1F2406C4）
对 `analysis/android-gop-dump.txt` 逐字比较，当前驱动只剩少量差异：

- `0x1F240400 CTRL0`：Android `0x4018`，旧 Linux `0xC018`。
  AI 判断原因：vendor `MHal_GRAPHIC_InitGopPart` 只在 `IsInit()` 假
  （HS_PIPE==0）时执行；Android normal HS_PIPE=0x11c，故 bit15=0。
- `0x1F2404A0`：Android `0x4000`，旧 Linux 0。
- `0x1F2404EC`：Android `0x8123`，旧 Linux `0x8120`。
- `0x1F2404FC`：Android `0x0BFF`，旧 Linux `0x0800`。
- `0x1F240600 W_CTRL0`（primary）：Android `0x4051`（blending bit14=1），
  旧 Linux `0x0051`（blending off）。
- `0x1F24047C MIU_SEL`：Android `0x1000`（AFBC bit12），Linux 0 —— 当前 buffer
  是线性 CMA 内存，不能照搬 AFBC 位，保留 0。
- `0x1F240604/608 W_RBLK`：framebuffer 地址不同，设计内差异。
- `0x1F240480` window priority：Android normal 只有 window0（0x0010），
  Linux 默认 overlay zpos=1 时为 0x0001；overlay 测试时由 zpos 决定。
- `0x1F240628 W_ALPHA`（primary）：Android `0x80FF`，Linux `0x00FF`；primary
  当前是 XRGB/线性缓冲，不设置 new-alpha-mode bit15，避免把未初始化的 alpha
  当透明。

## 2. 内核改动

### 2.1 活跃 GOP 额外寄存器（提交 `ef30a3924bc3`）

新增 `mstar_gop_align_active_extra()`，对活跃 GOP 应用 Android 运行态值：

```text
base+0x0A0 = 0x4000  (mask 0x4000)
base+0x0EC |= 0x3    (0x8120 -> 0x8123)
base+0x0FC = 0x0BFF  (mask 0x0FFF)
```

其中 `0x0FC` 读回为 `0x03FF`（bit11 在硬件上未保留），其余两项匹配；
显示不受影响。

### 2.2 CTRL0 DISP_EN 条件（提交 `18743356f1c0`）

`mstar_gop_init_gop_part()` 读取 `G_HS_PIPE`：

- 非零（Android normal / recovery 均为 0x11c/0x120 等）→ 主动清 CTRL0 bit15
- 为零 → 置 bit15

日志明确打印：

```text
InitGopPart: gop0 HS_PIPE=0x11c, DISP_EN cleared
InitGopPart: gop0 VDE, pixel-base, clock enabled
```

这使 GOP0 CTRL0 从旧 `0xC018` 变成 Android normal 的 `0x4018`；其他
VDE/MULTI_ALPHA/pixel-base/clock 初始化保留。

### 2.3 primary blending

`mstar_gop_plane_update()` 对 window0（primary）强制 `blend=true`：
`W_CTRL0` bit14=1，低字节 alpha=0xFF（不置 bit15 new-alpha-mode）。因此
primary `W_CTRL0=0x4051`，与 Android normal 一致；显示内容不变。

## 3. 双路径验证

镜像 `out/m7642-disp-gop0win.img` md5
`084ed3d5a4c0ccd1486cbcf906193076`（clean kernel `18743356f1c0`）。

recovery / GOP0：

```text
GOP instance 0 (2 GWIN)
InitGopPart: gop0 HS_PIPE=0x11c, DISP_EN cleared
Mode1 0x1f26216c=0x00c2
CTRL0  0x1F240400 = 0x4018
0x1F2404A0 = 0x4000
0x1F2404EC = 0x8123
0x1F2404FC = 0x03FF
0x1F240600 = 0x4051
0x1F240628 = 0x00FF
```

相机帧 `logs/camera/align2-recovery-20261224-0934.jpg`，bright=145119，
fbcon 正常。

normal / GOP2（一次性 bootcmd）：

```text
GOP instance 2 (1 GWIN)
InitGopPart: gop2 HS_PIPE=0x120, DISP_EN cleared
Mode1 0x1f26216c=0x00c2
CTRL0 = 0x4018
W_CTRL0 = 0x4051
```

相机帧 `logs/camera/align2-normal-20261224-0936.jpg`，bright=147916，
fbcon 正常。随后恢复 `tv-before-normal-736/752.bin` 并 powercycle 回
stock Android，`sys.boot_completed=1`。

## 4. 仍保留的差异/下一步

- `MIU_SEL bit12`（AFBC）不照搬（线性 buffer）。
- primary W_ALPHA bit15 不设（XRGB）。
- 0x4FC bit11 硬件读回不保留。
- 仍需补 vendor RegDMA/PerClientInit/DRAM 初始化与窗口/图层动态路径；
  活跃 GOP 的 vendor-extra 完整写尚未全部叠加。
