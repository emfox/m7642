# 439 · OPPO/Realme 源码的 MSTAR_CLKM 检查

已在解包源码上核对：

- `realme-tv-4.19.tar.gz`：
  - 无 `.gitmodules`；
  - `drivers/mstar2/` 为空目录；
  - 只有 generic `arch/arm64/arm-boards/plat-mstar/clock.c`。
- `kernel_mstar.tar.gz`：
  - `drivers/mstar2/drv/clkm/` 只有 `Kconfig`（`MSTAR_CLKM`）；
  - `drivers/mstar2/Kconfig` 只有 `source .../clkm/Kconfig`；
  - `drivers/mstar2/Makefile` 只有 `obj-$(CONFIG_MSTAR_CLKM) += drv/clkm/`；
  - `eMMC_platform.c` 有 `#ifdef CONFIG_MSTAR_CLKM` 引用，但源码中无 `clkm.h`/clkm 实现；
  - `mst_devid.h` 只定义 `MDRV_NAME_CLKM "clkm"` 和 device major/minor；
  - `mhal_gflip` 只有 `CKG_GOPGx` source 位定义；
  - 无 `ODCLK/IDCLK1/IDCLK2` 父时钟/速率表。

## 结论

这份 OPPO/Realme/MStar 源码同样没有 clock manager 实现；`MSTAR_CLKM`
是缺失的独立模块/子模块。不能从中补 GOP source parent/rate。
当前仍阻塞，需要完整 `clkm` 源码/模块或 M7642 datasheet。
