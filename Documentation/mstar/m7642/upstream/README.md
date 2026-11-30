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


## ⛔ 2026-11-30 决定：USB / PHY / mt76 三条**暂缓**

> **WiFi 还没调通，USB 层的行为不能算已经确定。**

具体理由：

* `ehci-mstar.c` 里的 `split_regs` / `mstar_uhc` 两条核心改动，语义是**在 WiFi 调试过程中反推出来的**
  （§103–§105：寄存器偏移 ×2、`CAPLENGTH=0x10`、PORTSC 不在 0x44/0x88 等）。
  一旦 WiFi 通了，这些结论可能还要修 ✗ ⟹ 现在送上去会被 review 打回 ✓
* `mt76` 侧同理：端点排序虽然像真 bug ✓，但它和"端点 halt / 异步发送"是同一堆现象里剥出来的 ✓
  结论可能变 ✗
* 唯一**与 USB/WiFi 无关、行为已经确定**的是 **eMMC 分区表解析器** ✓ ⟹ 只有它继续准备 ✓

**恢复条件**：WiFi 扫到 AP 并联上之后，再回头把 USB 层的结论复核一遍 ✓ 那时才整理 B/C 两条系列 ✓

## mt76（WiFi 侧）的 USB 改动该怎么归类

昨晚/今早调 WiFi 时改动集中在 `drivers/net/wireless/mediatek/mt76/`，
**属于 `linux-wireless` 这棵树**，和本目录的 EHCI 系列（`usb` 子系统）不是一个 maintainer ✗。

| 提交 | 内容 | 是否可上游 |
|---|---|---|
| `76fd2cd7e` 里的**端点排序** | `mt76u_set_endpoints()` 按端点号排序（原本可能拿到 0x08 而不是 0x04） | ✅ **可以**——这是上游代码里的真 bug，改动小、可独立成 patch（需从该提交里拆出来，去掉所有实验开关） |
| `76fd2cd7e` 里的 `FW_SCATTER→ep4` | 这颗固件在 AC_BE 上会"吞两块后卡死" | ⚠️ 需要**条件化**（只对这颗芯片/固件生效），否则会改掉其它芯片的行为 ✗ |
| `bd70ae961` `usb_unlink_urb` | 避免 `usb_kill_urb()` 无限等待 | ❌ 不可——这段代码（我们的异步有序发送器）**上游没有**，无从修起 |
| `a3182c5b3` 异步有序发送 | 消除端点 halt | ❌ 不可——行为级改动，且是我们自己的实现 |
| `51ad07447`/`9c39b3bdf` 1000 ms 超时 | 试过、无效、已回退 | ❌ 不可（净改动为零 ✓） |
| `0edf98b7f` 降噪 | 我自己的调试打印 | ❌ 不可 |
| `2ea1a39c6`/`540f73aef`/`119a0bcd8` | 探针 / 追踪 / 跳过不支持的命令 | ❌ 不可（bring-up 手段） |

⟹ **mt76 侧只有"端点排序"是干净可送的** ✓；其余要么是我们的实现，要么是实验开关 ✓

## EHCI 系列的一个硬前提

`ehci-mstar.c` **原始 290 行**（提交 `0d13b8ab5` ✓），**现在 407 行** ——
多出来的 117 行里 38 行是我加的 bring-up 探针（寄存器 dump、延迟工作、ASE 测试、PHY 窗口）✗

**送上游必须用 `0d13b8ab5` 里的干净版本** ✓，不能带任何探针 ✓
（同理：`cc3ecacb2` 要拆成"PHY 驱动"和"DTS 改"两条 ✗）

## 干净版驱动可以直接取

```bash
git show 0d13b8ab5:drivers/usb/host/ehci-mstar.c   > /tmp/clean-ehci-mstar.c    # 290 行
git show cc3ecacb2:drivers/phy/mstar/phy-mstar-m7642-usb2.c > /tmp/clean-phy.c   # 228 行
```
