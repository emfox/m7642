# MStar/SigmaStar 上游化：生态盘点 + 我们的两条可复用线索（2026-12-07）

> 起因：eMMC 的 FCIE 驱动找到了社区项目 **linux-chenxing**，于是把范围扩大到其它模块，
> 看还有谁在做 MStar 系列的上游化、我们能复用多少。

## 一、生态盘点（2026-12-07 搜索结论）

| 项目 | 覆盖 | 状态 |
|---|---|---|
| **[linux-chenxing](https://github.com/linux-chenxing)**（Daniel Palmer + Romain Perier）| MStar/SigmaStar **ARMv7** 摄像头/工业 SoC：MSC313/313E、SSD201/202D、SSC8336 等 | **唯一活跃的上游化项目**。主线已收：intc(5.10)、gpio(5.11)、clk/MPLL(5.12+)、timer、rtc、watchdog、SMP、pinctrl(在途)。**MMC(FCIE)、EMAC(macb)、DMA、USB PHY 只在他们的树里**。2025-12 仍在提 DT warning 修复补丁 |
| **[postmarketOS: KTC msd6a358m2c1](https://wiki.postmarketos.org/wiki/KTC_msd6a358m2c1_(ktc-msd6a358m2c1))** | **Mainz 家族 TV SoC**（MSD6A358，4×A35）| 页面明确写 **"not booting"**：该 SoC 没有下游源码，拼旧/新下游内核都编译不过，mainline 移植也无成果 |
| **[linux-chenxing Mainz 页](http://linux-chenxing.org/mainz/)** | MSD6A358 TV SoC 资料 | 只有框图/器件清单，无驱动 |
| 厂商侧 comake.online / 8ms.xyz / 启明云端 | SigmaStar SSD201/202D 的 SDK 与 OpenWrt/Buildroot BSP | 非上游，需注册/NDA |
| **MT9652 / m7642 专门项目** | — | **没有**（我们的板子 = MT9652，平台代号 m7642，Android 9 + Linux 4.9.118）|

**结论**：MStar 系上游化只有 linux-chenxing 一家，范围是 ARMv7 摄像头/工业；TV SoC 与 arm64 是空白。
但共享 IP（RIU 总线、FCIE、EMAC、fotg210 USB）让我们能直接复用他们的成果。

## 二、线索 1：以太网 —— 社区的 macb 补丁（**在 m7642 上不适用**）

linux-chenxing 在上游 `drivers/net/ethernet/cadence/macb_main.c` 里维护了 9 个 MStar 提交：

```
ba1c837c8  macb: Add support for MStar/SigmaStar EMAC
f71e0e2e2  Revert "Revert macb: support the two tx descriptors on at91rm9200"
cb38823f7  macb: Add support for MStar TX fifo
8ae951e09  macb: don't rely on u-boot to fix the rx descriptors      ← RX
6b8f20de0  macb: add hack for tx_ref and rx_ref needed for rmii       ← RX 时钟
dfe73aee   macb: mstar: Fix the magic register when using an external phy
0cbce3c2d / 2e1b9b4ee / 19867b885  瘦身、rebase 修复、暂关 XIU
```

`8ae951e09` 的核心（`msc313_init`）：

```c
	/*
	 * This switches to "software rx descriptors".
	 * Without this rx doesn't work like this driver thinks it should work
	 * and the controller corrupts the memory. So a must have.
	 */
	macb_writel(bp, MSC313_13A, 0x100);        /* 0x13A = 0x100 */
	macb_writel(bp, MSC313_JULIAN_104, 1);     /* 0x104 = 1 */
```

### 2.1 我们在 m7642 上实测：**这两条不成立**

MAC 寄存器块确认在 **`0x1F204000`**（`ethernet@1f204000`，偏移 `0x130` 处能看到 MAC 地址 `2c:e0:32:54:eb:a8`）。

| 访问 | 结果 |
|---|---|
| 32 位写 `0x1F20413A` | **Bus error**（0x13A 不是 4 字节对齐）|
| 16 位写 `0x1F20413A = 0x0100` | 读回仍 `0x0000`（**不保持**）|
| 32/16 位写 `0x1F204104 = 1` | 读回仍 `0x0000`（**不保持**）|
| 期间网络 | 正常（rx_packets 持续增长）—— 写入无害，但也没效果 |

⟹ 这两个偏移是 **msc313 专属**；m7642 的 MAC 有自己的寄存器表（厂方 `mdrv_emac_v3.c` 里，走 RIU 16 位访问）。
**macb 在 m7642 上要跑起来，需要先反出 m7642 自己的 MAC 寄存器表**，不是照抄两条写。

### 2.2 顺带纠正一个旧结论

板上 eth0 现在跑的是 **厂方驱动 `Mstar-emac`**，而且 **RX 完全正常**（`CONFIG_MACB is not set`，macb 根本没编进内核）。
所以"以太网卡在 RX"只是指 **macb 这条替代路径**，网络本身没有故障。

## 三、线索 2：eMMC —— 社区 `mstar-fcie.c` 移植（**已完成到"能编译"**）

### 3.1 做了什么

| 文件 | 内容 |
|---|---|
| `drivers/mmc/host/mstar-fcie.c` | 从 linux-chenxing 取来（Daniel Palmer，~700 行，GPL），加头注释说明来源与改动 |
| 同上 | 新增 compatible **`mstar,m7642-fcie`** |
| 同上 | **无中断也能工作**：没有 IRQ 时轮询 INT 寄存器（`fcie->polled`），因为厂方的中断号是私有编号（`MSTAR_IRQ_BASE + n`），没有可用的 GIC SPI |
| 同上 | **时钟可选**：没有 clk 时保持已编程的时钟（m7642 目前没有 FCIE 的 clk 驱动）|
| 同上 | 适配 7.x API：`.hw_reset` → **`.card_hw_reset`**；`remove()` 改为 **void** |
| `drivers/mmc/host/Kconfig` | 新增 `MMC_MSTAR_FCIE`（tristate，`select REGMAP/REGMAP_MMIO`，默认不选）|
| `drivers/mmc/host/Makefile` | `obj-$(CONFIG_MMC_MSTAR_FCIE) += mstar-fcie.o` |

寄存器表对得上：社区用字节偏移（BLOCK_COUNT 0x20、CMDRSP_SIZE 0x28、SD_MODE 0x2c、FIFO 0x80），
厂方 `mstar-mci` 用字索引（0x08 / 0x0A / 0x0B / 0x20）——**正好 ×4 关系**，同一块 IP。

### 3.2 状态

**已完整构建成模块**：

```
drivers/mmc/host/mstar-fcie.o        CC [M]，无 warning
drivers/mmc/host/mstar-fcie.ko       19,184 字节
~/coding/m7642-build/out/mstar-fcie.ko   ← 留档一份
```

验证通过后已把 `CONFIG_MMC_MSTAR_FCIE` 恢复为**未选**并重建 `disp1` 的 Image（`ws.sh build`，rc=0），
所以**工作区与已刷镜像保持一致，不受这次移植影响**。
内核提交：`f5a72e1c0`。

### 3.3 还缺什么（按顺序）

1. **GIC 中断号**：需要从厂方的中断表/MI 数据里确定 FCIE 的 SPI；找不到就先走轮询（已实现）。
2. **时钟**：m7642 的 FCIE 用固定档发生器（12/24/32/36/48 MHz…），要么写个小 clk provider，要么在驱动里加一张档位表（厂方 `FCIE_CLK_*`）。
3. **DT 节点**：`reg = <0x1f222600 0x100>`（RIU 里 `0x8980 << 2`）、`compatible = "mstar,m7642-fcie"`、`bus-width = <8>`、`non-removable`。
4. **绑定风险**：`mstar-fcie` 与厂方 `mstar-mci` **驱动同一块硬件**，只能有一个绑定；
   而 **根文件系统就在这块 eMMC 上** ⟹ 切驱动必须有人在场（无串口，切错就失联）。

## 四、建议的推进顺序

1. **向 linux-chenxing 报到**：Daniel Palmer（`daniel@0x0f.com` / `daniel@thingy.jp`）+ Romain Perier。
   说明我们有 MT9652/m7642（arm64 TV SoC），FCIE 寄存器表与 msc313 一致，愿意贡献 m7642 支持并测试。
2. **eMMC**：补齐 3.3 的 1–3，先在**不绑定**的情况下验证 probe（`driver_override` 手动 bind，失败就 unbind 回 `mstar-mci`）。
3. **以太网**：macb 路线需要 m7642 的 MAC 寄存器表 —— 从厂方 `mdrv_emac_v3.c` 反推，把 `msc313_init` 换成 `m7642_init`。
4. 我们的 4 条 eMMC 性能补丁**不必单独上游**：块大小/块数那条社区驱动本来就对，其余三条是厂方驱动的毛病。
