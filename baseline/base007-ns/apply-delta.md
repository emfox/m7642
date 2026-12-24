# base007-ns

`base007-ns` = `base006-ns-reorg` (9 feature-squashed commits from v7.4)
+ display-base 4 patches.

- 9 reorg commits: platform/boot+DTS, clocks, eMMC/FCIE, EMAC, USB/PHY,
  WiFi/mt76, partition parser, legacy fbdev, debug instrumentation.
- 4 display commits: DTS display/fbcon, mstar-gflip, mstar-pnl, DRM_MSTAR.
- Tree matches `display-base` tag `b93211bd11b5` exactly.
- Config = base006-ns config + the no-input display configuration used for
  the display-base/Flex Launcher test image `51d180d7...`.
- Initramfs = base006-ns initramfs + display-base test init.c/init (auto
  mstar-gflip fallback + fbcon banner).
- Local build only; TV was in use and not touched.

## Patch 0001 再拆分（2026-12-24）

原 0001（platform/bring-up）按内容拆成 4 个 commit：

1. dts v3：upstream DTS v3 的 binding / platform / base SoC+board DTS；
2. 新增 dts：M7642 eMMC PLL/CLKGEN0/FCIE DTS；
3. 本地私有节点：EMAC、USB WiFi、logdump、emac_late bootargs；
4. 其它 bring-up 和杂项：arch/arm64 早期 bring-up、最终 platform Kconfig/MAINTAINERS。

最终树仍为 `7af05e68b9e8020fdb1d0aa885f5f5647715d188`（与原 base007-ns 一致）。

## 本地私有节点顺序调整

- `m7642.dtsi` 的 USB WiFi 私有节点移到 watchdog/uart0 之后；
- board reserved-memory 中 display 节点排在本地私有 `m7642-channel`/
  `usb_dma_pool` 之前；
- 仅调整顺序，不改变节点内容、引用和功能。

## eMMC commit 5/6 重做

原 clock/mmc 两个混合 commit 拆成：

- `phy: add PHY_MODE_MMC for MMC timing selection`
- `dt-bindings: clock: add the MStar M7642 eMMC PLL and CLKGEN0`
- `clk: mstar: add the MStar M7642 eMMC PLL and CLKGEN0`
- `irqchip: mstar: allow MST_IRQ on ARCH_MSTAR`
- `dt-bindings: mmc: add the MStar M7642 FCIE controller`
- `mmc: mstar-fcie: add the MStar M7642 FCIE eMMC host driver`
- `mmc: mstar-mci: add legacy vendor MCI bring-up driver and M7642 core quirks`

前 6 个按 patches/fcie 的干净系列；MCI 与 MMC core quirks 单独留下本地。

## 2026-12-24 19-patch 重排

- 去掉 legacy MCI commit（`mstar-mci/*`、`drivers/mmc/core/*` quirks、MCI Kconfig/Makefile）。
- 分区解析从 WiFi 后移到 FCIE host 与 EMAC 之间。
- 去掉独立的 legacy fbdev base commit：gflip 基座并入 `mstar-gflip` display
  commit，pnl 基座并入 `mstar-pnl` display commit。
- 最终树相比 21-patch 版本只少了 MCI 相关文件/改动。

## 2026-12-24 删除启动 stage beacon / kernel watchdog

- 删除 `arch/arm64/kernel/m7642-wdt.c` 及 Makefile 规则；
- 删除 `MSTAR_M7642_BEACON` Kconfig；
- 删除 `m7642_beacon`、`m7642_mark` 及 `m7642-dtb.S` 中 beacon 汇编；
- `head.S`、`pi/map_range.c` 恢复为 v7.4 原状；
- `project setup.c` 仅保留 BUILTIN_DTB 覆盖，去掉 beacon 注释；
- `m7642-dtb.S` 只保留 `.incbin` built-in board DTB；
- 删除后 image `d45a45ad...` 已上机验证：boot、DRM/fb0、FCIE 26 分区、
  Weston/Flex 活跃运行、dmesg 0 条 flip/commit 超时。

## 2026-12-24 加入 RTC/IR/watchdog

在 base007-ns 尾部增加 3 个 commit：
- 0020 rtc: mstar: add M7642 PM RTC driver
- 0021 input: mstar: add M7642 RCA IR remote receiver
- 0022 watchdog: msc313e: allow building on ARCH_MSTAR

配置启用 INPUT_EVDEV/INPUT_MISC/INPUT_MSTAR_IR、RTC_CLASS/RTC_DRV_MSTAR_M7642/
HCTOSYS、WATCHDOG/MSC313E_WATCHDOG。base007(non-ns) 未动。
