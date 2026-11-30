# 上游形态与完成度（2026-11-30）

本目录收集"可以直接送上游"的补丁。先看清每个子系统处在什么形态 ——
**能照上游骨架写的（只填差异）才可能短；没有基类的就得自带整套实现。**

| 子系统 | 我们的文件 | 行数 | 上游基类 | 形态 | 完成度 |
|---|---|---|---|---|---|
| USB EHCI 胶水 | `drivers/usb/host/ehci-mstar.c` | **407** | `ehci-platform` + `ehci_driver_overrides` | ✅ 上游 idiom | ✅ **写完** |
| USB PHY | `drivers/phy/mstar/phy-mstar-m7642-usb2.c` | **228** | PHY framework | ✅ 上游 idiom | ✅ 写完 |
| 有线网 | `macb` + `MACB_QUIRK_{RX_NO_SOF,TX_SINGLE_FRAME}` | **+59/−3** | `macb` + `macb_config.quirks` | ✅ 可选 quirk | ⏳ **未收尾** |
| **eMMC** | `drivers/mmc/host/mstar-mci/*` | **15,024** ✗ | **无**（不是 sdhci、不是 dw_mmc） | ❌ 厂商 HAL | ❌ 需重写（估 ~800–1500 行） |
| 分区表解析 | `block/partitions/mstar.c` | **105** | `block/partitions` 框架 | ✅ 标准后端 | ✅ **可送**（本目录唯一现成补丁） |

## 结论

* **能"只填差异"的**：EHCI（overrides 表）、EMAC（quirk 表）、PHY（framework）——
  它们共同点是**上游已经有一个能做全部脏活的基类** ✓
* **eMMC 没有这个基类** ✗ ⟹ 不存在"59 行搞定"的可能 ✗，
  最小可送形态是"只实现 `mmc_host_ops.request()` + `set_ios()` + 描述符"✓（估 800–1500 行）
* 厂商 HAL 那 15k 行里，卡初始化时序、速度模式、总线宽度**都由 MMC core 负责** ✗，
  所以"照抄"反而是负担 ✓

## 本目录内容

| 文件 | 说明 |
|---|---|
| `0001-block-add-a-partition-parser-for-MStar-mboot-tables.patch` | **可直接送**：MStar bootloader 分区表解析器（126 行改动） |
| `emmc/README.md` | eMMC 补丁集的说明：包含什么、排除什么、送之前要改什么 |
