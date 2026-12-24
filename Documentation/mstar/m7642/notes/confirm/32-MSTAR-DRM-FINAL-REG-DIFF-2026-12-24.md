# 32 · 2026-12-24 活跃 GOP0 与 Android normal 的最终寄存器差异

> **⚠ 2026-12-24 10:58 纠错：** 本文“双路径正常/CTRL0=0x4018 对齐成功”的结论是错的，
> 当时把相机平均亮度当成显示成功，实际是黑屏+环境反光。必须保持 `DISP_EN` 置位
> （GOP0 CTRL0=0xC018），并用 fbcon 文字视觉判据；详见
> [34-MSTAR-DRM-BLACK-SCREEN-REGRESSION-2026-12-24.md](34-MSTAR-DRM-BLACK-SCREEN-REGRESSION-2026-12-24.md)。


> 状态：**当前测试镜像（`084ed3d5a4c0ccd1486cbcf906193076`，kernel HEAD
> `18743356f1c0`）的 GOP0 与 Android normal dump 在 0x1F240400..0x1F2406C4
> 范围内只剩 8 个差异；其中 7 个是线性 buffer/双平面/动态状态造成的有意差异，
> 1 个（`0x1F240424` bit1）仍未归因。** 其余寄存器均逐字一致。

## 1. 比对方法

- Linux 测试镜像 recovery/GOP0 启动后，通过 SSH `devmem ... 32` 连续读取
  `0x1F240400..0x1F2406C4`，保存为
  `logs/linux-gop-dump-aligned.txt`。
- 与 `analysis/android-gop-dump.txt` 中同地址的 32-bit 值比较。

## 2. 剩余 8 处差异

| 地址 | Android | Linux | 解释 |
|---|---|---|---|
| `0x1F240420` | `0x00BA` | `0x40BB` | GOP_INT：bit14 随帧翻转（本 Linux 值为采样时刻）；driver 置 bit1 VSYNC EN；动态位，不要求相等 |
| `0x1F240424` | `0x0806` | `0x0804` | reg 0x09：差 bit1，尚未归因；不影响显示，保留待查 |
| `0x1F24047C` | `0x1000` | `0x0000` | MIU_SEL bit12 = AFBC_EN；Linux 是线性 CMA buffer，不能照搬 AFBC 位 |
| `0x1F240480` | `0x0010` | `0x0001` | window priority：Android normal 只有 window0 使能；Linux 默认 overlay zpos=1 在 primary 之上（zpos swap 时变 0x0010） |
| `0x1F2404FC` | `0x0BFF` | `0x03FF` | Linux 写入 0x0BFF 后 bit11 读回仍为 0（硬件未保留/未实现） |
| `0x1F240604` | `0x4000` | `0x0000` | W_RBLK 低：各自 framebuffer 地址不同，设计内 |
| `0x1F240608` | `0x3024` | `0x7B90` | W_RBLK 高：`0x30244000` vs Linux CMA `0x7B900000` |
| `0x1F240628` | `0x80FF` | `0x00FF` | primary W_ALPHA bit15 new-alpha-mode；Linux primary 是 XRGB/线性，不启用像素 alpha，避免未初始化 alpha 变透明 |

## 3. 已一致的项（节选）

| 地址 | 值（Android = Linux） |
|---|---|
| `0x1F240400` CTRL0 | `0x4018` |
| `0x1F240404` CTRL1 | `0x0002` |
| `0x1F240408` RATE | `0x0018` |
| `0x1F240464` BW | `0xDFD0` |
| `0x1F240470` | `0xD2FD` |
| `0x1F2404A0` | `0x4000` |
| `0x1F2404A4` | `0x80DD` |
| `0x1F2404C0/4C4` STRCH HSZ/VSZ | `0x03C0 / 0x0438` |
| `0x1F2404D4/4D8` STRCH HSTR/VSTR | `0x0800 / 0x0800` |
| `0x1F2404EC` OLDADDR | `0x8123` |
| `0x1F2404F0` MULTI_ALPHA | `0x1790` |
| `0x1F24050C/510/514/518` CSC 表 | `0x3210 / 0x7654 / 0xBA98 / 0xFEDC` |
| `0x1F240544/548/54C` | `0x3FFF / 0x3FFF / 0x0FFF` |
| `0x1F2405F8` GOP_MUX | `0x0081` |
| `0x1F240600` W_CTRL0 | `0x4051` |
| `0x1F240614/620/624` W_HEND/VEND/PITCH | `0x0780 / 0x0438 / 0x0780` |
| `0x1F240640/644` W_SIZE | `0x9000 / 0x007E` |
| `0x1F26216C` Mode1 | `0x00C2` |
| `0x1F260018` OSD enable | `0xF800` |

## 4. 结论

GOP0 活跃实例的全局/窗口寄存器与 Android normal 已基本逐字一致；剩余 8 项中
`0x424` bit1 是唯一未解释项，其余为线性缓冲、双平面优先级、AFBC 或动态
VSYNC 状态差异。显示功能在 recovery/GOP0（测试镜像）与 normal/GOP2（bootcmd）
两路均验证正常；当前 TV 已回 stock Android 在线。

后续工作：继续补 `0x424` bit1 归因、vendor 剩余 init 子序列，以及窗口/图层
动态路径与 MI_OSD/HWC/AOSP 显示栈。
