# base006-ns 相对 base006 / base005-ns

`base006-ns` 是 no-storage 基线，同时把 FCIE 换成了最新 13-patch 版本。

| 项 | base006 | base006-ns |
|---|---|---|
| kernel base | v7.4 + base005 307 patches + UART console | 同 base006，另加 FCIE 13-patch |
| 内核 patch 数 | 308 | **321**（完整序列在 `kernel/patches/`） |
| MMC | vendor MCI（MCI=y） | **MCI=n**；FCIE=m |
| FCIE driver | 旧本地驱动（已移除） | **最新 13-patch mstar-fcie** |
| eMMC clocks | 无 split model | **PLL/CLKGEN0 built-in，split model** |
| FCIE interrupt | 无 | **mst_intc + MST_IRQ** |
| DTS | 本地私有 USB/EMAC/WiFi，无 FCIE clock model | **upstream v3 base + 13-patch FCIE + 必要 EMAC/USB3/logdump 私有节点**（仅 UART0） |
| console | ttyS0 + tty0 | 同 base006 |
| initramfs | Debian rootfs switch | **base005-ns no-storage dropbear initramfs** |
| 存储出现条件 | 启动即 mmcblk（MCI） | 启动无 mmcblk；手动 insmod FCIE 后出现 |

内核新增/相关的 13-patch 实现：

- eMMC PLL binding + driver + SDR PHY 初始化
- CLKGEN0 binding + driver + clock-generator sources
- FCIE binding + driver
- MST_IRQ Kconfig 允许 ARCH_MSTAR
- FCIE MAINTAINERS 条目

本地适配：

- FCIE 节点放进 `fcie-dma-window`，带 CLKGEN0 FCIE clock 和 `mst_intc`。
- 保留 base005-ns 现有 EMAC/USB/WiFi 私有 DTS（不是 upstream base DTS）。
- MCI=n 时为 EMAC HAL 提供 `mstar_pm_base` fallback 定义。

构建/运行：

```sh
tools/host/ws.sh init base006-ns <ws>
MSTAR_SRC=/home/emfox/coding/m7642-build/kernel/base006-ns tools/host/ws.sh build <ws>
# image 不归档；md5 见 META / fingerprints.txt
# 启动后手动测试 FCIE:
#   /bin/busybox insmod /lib/modules/$(uname -r)/mstar-fcie.ko
```
