# 厂方代码的来源（已查证，2026-12-08）

## 结论

我们树里的厂方内核代码（eMMC `mstar-mci`、显示、HDMI、USB 等）来自
**MTK/MStar 的 `mstar2` SDK，Linux 4.9.118，`t22` / `m7322` 世代**。

**这是"平台通用的 TV BSP"，不是 m7642 专属实现。**

## 证据

| 项 | 内容 | 出处 |
|---|---|---|
| 树名与版本 | `kernel_mstar-main` 4.9.118 | `drivers/mmc/host/mstar-mci/mstar_mci_shim.h` 的注释 |
| 原路径 | `drivers/mstar2/{drv,hal}/…/mmc` | 同上 |
| 世代 | `Copyright(C) 2019 MediaTek Inc.`、`arch/arm64/configs/t22_defconfig`、`drivers/mstar2/hal/m7322/…` | `RULES.md:210` |
| 外部佐证 | Fire TV / Grundig Vision 6 的树是 `kernel/mstar/t22/`、`t22_fhd_defconfig`；Hisense 小玉山是 m7322；MStar 机顶盒日志里有 `drivers/mstar2/drv/emac/mdrv_emac.c` | `notes/static/N-wifi-miu.md:2757` |

## 关键推论

**4.9.118 是整个 m7642/MT9652 平台的通用内核版本**，与品牌无关：

| 设备 | 平台 | 内核 | 固件指纹 |
|---|---|---|---|
| 本机（TCL/FFALCON 65S535D Pro）| `m7642` | 4.9.118+ | `PPR2.180905.006.A1` / `TVOS-04.16.031.01.12` |
| 小米 MiTV-MFTP0 | MT9652 / `m7642` | 4.9.118 | 同上 |
| 当贝 D5X | `m7642` | 4.9.118+ | 同上 |
| OPPO `OPPOCNM652` / `A55UQB00` | MStar `m7642` | 4.9.118+ | 同上 |

⟹ 任意一家 m7642 电视的 GPL 包，内核侧都是同一套 `mstar2` 代码。

## 缺口

1. **没有记录下载 URL** ✗ —— 文档里搜不到任何来源链接。
2. **那份树不在磁盘上** ✗ —— `~/coding` 下没有 `kernel_mstar-main`。

## 已经查过、确认没有的公开源（2026-12-08）

| 来源 | 结果 |
|---|---|
| TCL 的 17 个 GPL 仓库（`github.com/TCLOpenSource`）| **无 mt9652/m7642**；只有 rtk2841/rt2851mr/mt9221/a311d2/mt9653/tc8000/rt2875p/mt9618/mt9655/T982/mt9221U/rt2881/rt9653ftv 等 |
| `linux-chenxing/linux-chenxing-vendor-slop` | SigmaStar **infinity6**、内核 **4.9.84** ⟹ 不是这个 |
| `shenzong168/android_device_tcl_tcl_m7642` | TWRP 自动生成的 device tree，**无内核源码**；仅 `BOARD_KERNEL_BASE := 0x20278000` 有用 |
| `trmykqmbp5br-blip/oppo-tv-root` | OPPO TV（`OPPOCNM652` / m7642 / 4.9.118+ / `PPR2.180905.006.A1`）root 研究笔记，**无内核源码**；但确认了平台与版本 |

## 影响

| 用途 | 影响 |
|---|---|
| 重写 eMMC/以太网驱动 | **无** —— 手上的代码就是那份 drop 的完整内容，寄存器定义与 HAL 序列都在 |
| 合规/审计 | 有缺口 —— 只能指到"某个 t22/m7322 的 4.9.118 GPL 包"，指不到具体 URL |
| 拿 m7642 专属 HAL（`hal/m7642/…`）| 受影响 —— 需要另一份包 |

## 下一步（若要补齐来源）

1. 向 TCL 申请本机型 GPL 源码（他们有 GitHub 组织，但未发布该机型）；
2. 或取**任意** t22/m7322 电视（Fire TV / Grundig / Hisense）的 GPL tarball 作为可核对参照——
   代码同一套；
3. 或从 OPPO/小米的 GPL 发布渠道找 m7642 的包，那样能拿到 `hal/m7642/…`。

## 再次提醒

m7322 世代的寄存器表**不能**直接套到 m7642：以太网实测反例是 `RBQP`(0x18) 读回 0、写不进去，
真正的 RX 环指针在 XIU32 窗口 `0x1F3A4200+0x30`（`RULES.md:163`）。
