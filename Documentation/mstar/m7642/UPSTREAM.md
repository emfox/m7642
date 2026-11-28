# 有线网口的上游化路线（2026-11-29 决定：**走 B，`macb` glue**）

> 结论先行：**B —— 把 m7642 的 EMAC 做成上游 `drivers/net/ethernet/cadence/macb` 的一个平台 glue**，
> 而不是长期维护现在这 9.2k 行的独立驱动（C）。现有独立驱动继续作为**出货基线 + 参照实现**，
> 直到 B 的原型跑通为止。

## 1. 判据一：这颗 MAC 是 Cadence GEM（寄存器表逐项相同）

| 厂方 `mhal_emac_v3.h` | 上游 `macb.h` |
|---|---|
| `REG_ETH_CTL` 0x00 / `CFG` 0x04 / `SR` 0x08 | `MACB_NCR` / `MACB_NCFGR` / `MACB_NSR` |
| `REG_ETH_TAR` 0x0C / `TCR` 0x10 / `TSR` 0x14 | `MACB_TAR` / `MACB_TCR` / `MACB_TSR` |
| `REG_ETH_RBQP` 0x18 | `MACB_RBQP` |
| `REG_ETH_RSR` 0x20 / `ISR` 0x24 / `IER` 0x28 / `IDR` 0x2C / `IMR` 0x30 | 同偏移一字不差 |
| `REG_ETH_MAN` 0x34（PHY 维护） | `MACB_MAN` |

描述符格式也对得上（addr 里的 wrap 位 + 第二字低位的帧长）。厂方代码里没有任何
`macb`/Cadence 字样 ⟹ **MTK 自己写了一份 GEM 驱动**，但驱动的是**标准 GEM 核**。

## 2. 判据二：上游已经为"同核不同 SoC"留了接口

* `struct macb_config`（`caps`/`dma_burst_length`/`init`/`clk_init`），上游有 **20 个**实例
  （at91sam9260、pc302gem、sama5d2/29/3/4、fu540…）；
* `macb_readl/macb_writel` 是**每设备的函数指针**（`bp->macb_reg_readl`），probe 里按 `native_io`
  选两个内建实现 ⟹ 我们的 **16 位 / 2N 索引寻址**只要把它挪进 `macb_config` 就能覆盖
  （约 10 行的小补丁，正是上游能接受的那种）。

## 3. 为什么不是 C（长期独立驱动）

| 维度 | macb 路线（B） | 独立驱动（C） |
|---|---|---|
| 代码量 | glue ~200–400 行（+ 上述 10 行 macb 扩展） | 需要把 9.2k 行裁到 2–3k 并改用内核 API |
| 维护 | PHY/mdio、ethtool、PTP、多队列、TSO 白拿 | 全部自己维护 |
| 可接受性 | 与 20 个既有 SoC glue 同构 | "又一个 2–3k 行 SoC 网卡驱动"，要靠硬件理由说服评审 |
| 风险 | **TX 环（TBQP）在本核上未验证** | 无新增风险（已跑通） |

## 4. 唯一的未知：TX 用环还是单帧

* 厂方 TX 走 **TAR/TCR 单帧**（`mdrv_emac_v3.c:1245/1248`），没有 TX 环；
* `macb` 的 TX **必须**用队列环（`MACB_TBQP` + `MACB_TX_USED` 握手）；
* 但**RX 侧厂方用的是 32 个描述符的环**（`RBQP`），同一 DMA 引擎通常收发对称 ⟹ TBQP 很可能存在。

## 5. 三步验证（判 B 是否成立，代价可控）

1. **确认 GEM 版本**：读 `MACB_MID`(0xFC)，`(id>>16)&0xfff >= 2` 即 GEM。
   目前从 `/dev/mem` 读该偏移得到 `0x6540`（ISR 的值）、`2*0xFC` 处为 0 —— 说明**光圈映射还没弄清**，
   要在**驱动里**用 `MHal_EMAC_ReadReg32(0xFC)` 读一次（用户态写/读这个窗口不可靠，已实测）。
2. **原型 probe**：DT 换成 `compatible = "mstar,m7642-emac"` + `macb_config`，只要能
   probe、拿到 PHY、`ip link` 起来即算第一关。
3. **TBQP 判决**：让 macb 发一帧（`ping`）。通则 **B 成立**，按 §6 收敛上游补丁；
   不通（TBQP 写不进/帧不出去）则**退回 C**，并把这条实测写进本文档。

## 6. 若 B 成立，上游补丁的最小形态

1. `drivers/net/ethernet/cadence/macb.h`：`macb_config` 增加 `readl/writel` 两个可选项；
2. `macb_main.c`：`macb_probe` 里优先用 config 提供的访问器；新增 `m7642_config`；
3. `drivers/net/ethernet/cadence/Kconfig` + `of_match`：加 `"mstar,m7642-emac"`；
4. DT binding：`Documentation/devicetree/bindings/net/cadence,macb.yaml` 增补 compatible，
   说明**内部 PHY（Albany，MDIO addr 0）** 与中断门（MStar INTC→GIC SPI 9）；
5. 平台侧仍需一小段（可以在 glue 的 `init()` 里做）：解除 MStar INTC 对该 SPI 的屏蔽。

## 7. 无论走哪条，现有驱动都该先做的清理（对 B/C 都有用）

1. 用 **DMA API** 取代"线性映射 + 手写 cache 维护"（现有做法是因为厂方代码绕过了 DMA API）；
2. 去掉全局 `mstar_pm_base` 依赖，驱动自己 `ioremap` 并改用 `readl/writew`；
3. 删 `M7642 MARK` 打印、canary 页停放、`m7642_rx_poll_*` 死代码、WoC/未用分支；
4. 保留厂方 RX 环逻辑（已验证可用），作为 B 的原型参考。

## 8. Spike 进度（2026-11-29 06:1x–06:4x，分支 `m7642-macb-spike`）

**已保存的现状**：内核 tag `m7642-net75-lan-baseline`（`a21497948`），驱动目录另存
`~/coding/m7642-build/backups/mstar-emac-net75-20261129-0613.tar.gz`；文档 tag `m7642-net75-docs`。

**已做的 B 原型**（提交 `3cf29f947`，91 行）：

| 改动 | 内容 |
|---|---|
| `macb.h` | `macb_config` 增加可选 `readl/writel`（+ 前置声明 `struct macb`） |
| `macb_main.c` | `m7642_readl/writel`（16 位双半字 + 偏移×2）、`m7642_unmask_intc()`（INTC 解屏蔽）、`m7642_config`、`of_match` 增加 `"mstar,m7642-emac"`、probe 里让 config 的访问器优先 |
| DTS | compatible 改为 `mstar,m7642-emac`；加 `clocks/clock-names`；根节点加 `fixed-clock`；`phy-mode = "rmii"`；`ethernet-phy@0` 子节点 |
| `mk-config.sh` | 新增 `--with-macb`（MACB/PHYLIB/OF_MDIO/PHYLINK on，**MSTAR_EMAC off**，带 verify 断言） |

**实测结果（macb1 / macb2 / macb3，boots 192–194）**：

```
eth0: absent (errno=19)                       ← /init 找不到网口
macb[..]: 1f204000.ethernet driver=unbound    ← 平台设备在，但没有驱动绑定
（所有已存镜像里搜 "macb"：0 条消息，连 probe 失败都没有）
ncr@0x00=0  IMR=0x1fff  RBQP=0                ← MAC 完全没被初始化
```

⟹ **`macb_probe()` 根本没被调用**（不是 probe 失败——失败会打印 `probe with driver macb failed`）。

**下一步要查的三件事**（按代价排序）：

1. `1f204000.ethernet` 的 `of_node` 在 sysfs 里读不到（`errno=2`），而设备本身存在 ⟹
   先确认这个平台设备到底是不是从我们的 DTS 节点创建出来的（列 `/sys/bus/platform/devices/` 与
   该设备目录内容，读 `uevent` 看 `OF_COMPATIBLE_0`）；
2. 若没有 of_node ⟹ 说明 DT 节点没被 `of_platform_populate` 收编（父节点 `soc` 的
   `compatible`/`ranges`/`status` 需要复核），这与"厂商驱动当年能 probe"矛盾，需要解释；
3. 若 of_node 正常 ⟹ 抓**早期** dmesg（现转储只保留最后 64 KB，被我们的日志冲掉了），
   看 `macb` 是否因 `pclk`/PHY 而 `-EPROBE_DEFER`。

> 注：`macb1`–`macb3` 三发都以 `NO RETURN` 结束（机器挂住，需断电恢复），但介质里 `/init` 的记录完整，
> 结论可用。恢复流程照 `RULES.md` §6。
