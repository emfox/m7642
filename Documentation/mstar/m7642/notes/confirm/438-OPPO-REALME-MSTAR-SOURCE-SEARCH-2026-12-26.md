# 438 · OPPO/Realme MStar 源码搜索

## 找到的源码

- `/home/emfox/coding/m7642/tools/tv/kernel-lab/realme-tv-4.19.tar.gz`
  → `realme_Smart_TV_4K-kernel-source-master/`（382 MB）
  - 有 `m7642` 配置文件；
  - `drivers/mstar2/` 在 tar 中只是空目录（子模块/未打包）；
  - `arch/arm64/arm-boards/plat-mstar/clock.c` 是通用 CPU clock 桩。
- `/home/emfox/coding/m7642/tools/tv/kernel-lab/kernel_mstar.tar.gz`
  → `kernel_mstar-main/`（139 MB）
  - 有完整 `drivers/mstar2/` 和 `hal/m7322/gflip/mhal_gflip.c`；
  - `drivers/mstar2/drv/clkm/` 只有 `Kconfig`（`config MSTAR_CLKM`），
    **没有 clkm 实现/Makefile**；
  - `mhal_gflip.c` 只有 `CKG_GOPG0_ODCLK/IDCLK2/IDCLK1` 的 source 位定义，
    没有父时钟/速率表；
  - 没有 `CKG_ODCLK`/`CKG_IDCLK` 速率表。

## 结论

OPPO/Realme 的 MStar 4.19 源码确实存在，但 clock manager（`MSTAR_CLKM`）
实现是缺失/预编译/子模块；它仍然不能提供 GOP source 的父时钟/速率。
需要另外找到 `clkm` 实现、vendor datasheet 或对应预编译 clock manager。

## 路径

- 解包路径：`/home/emfox/coding/m7642-build/analysis/oppo-src/`
- 原始归档：`tools/tv/kernel-lab/realme-tv-4.19.tar.gz`
- 原始归档：`tools/tv/kernel-lab/kernel_mstar.tar.gz`
