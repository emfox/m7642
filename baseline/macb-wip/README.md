# macb for m7642 —— 工作补丁集（WIP，2026-12-05）

## 这两个 patch 是什么

从 `linux-git` 的 **HEAD（干净的主线 7.3.5）** 导出的**完整改动集** ✓：

| 文件 | 行数 | 内容 |
|---|---|---|
| `macb-m7642.patch` | 895 | `macb_main.c` +637、`macb.h` +22、厂方 `mhal_emac_v3.c` +19、`mdrv_emac_v3.c` +9 |
| `macb-m7642-dts.patch` | 43 | DT：`reg` 属性 + `fixed-link` + `phy-mode` |

**应用方式**（在 `linux-git` 里）：
```sh
git apply baseline/macb-wip/macb-m7642.patch
git apply baseline/macb-wip/macb-m7642-dts.patch
```

## 已经验证的（有实测对照 ✓）

**macb 能在这颗 MAC 上 probe、注册 netdev、绑定成功** ✓：
```
macb: macb_probe enter → clk_init → configure_caps → mdiobus_register → mii_probe ✓
eth0 由 macb 驱动 ✓  driver=macb ✓
```

**关键判断：这颗 MAC 是 AT91RM9200 风格的 Cadence MACB** ✓
证据：厂方 `mhal_emac_v3.h` 的 `REG_ETH_TAR=0x0C` / `REG_ETH_TCR=0x10`，
正是 `macb.h` 里标注 "AT91RM9200 only" 的两个寄存器；而 GEM 的 `TBQP=0x1C`
在厂方表里是 `REG_ETH_BUFF` ✓

## 已确证可用的路径

**warm 交接**（厂方先 probe 并载过流量 → unbind → bind macb）✓ —— **2026-12-05 曾实测成功**：
```
up rc=0
eth0 UP <BROADCAST,MULTICAST,UP,LOWER_UP>
eth0: Link is Up - 100Mbps/Full - flow control off
ping -c 3 192.168.10.1 → 3/3，0% 丢包，0.707~1.175 ms
RX 72628 B / 701 包，0 错误    TX 29054 B / 157 包，0 错误
```

## 仍未解决的（阻塞）

**`ip link set eth0 up` 会硬锁死机器** ✗ —— 已确证：
- 硬件健康 ✓（厂方交接前刚跑过 RX 92314 B / 850 包，零错误 ✓）
- 交接成功 ✓（`driver=macb` ✓）
- **`ip link set eth0 up` 是最后一条日志** ✗ ⟹ 100% 在 `at91ether_open` ✓

**⟹ 而上面那段 warm 成功记录说明 `at91ether_open` 曾经走通过** ✓ ⟹
**⟹ 当前这份 patch 与那次的状态有差异** ✗ —— 那次的源码没有单独存档（只记了行为 ✓），
所以差异无法用 diff 定位 ⚠️

## 已排除的（12 项针对性修复，全部无效）

1. `m7642_alloc_linear` 替代 `dma_alloc_coherent`
2. `RBQP`/`TAR` 寄存器地址 `- 0x20000000` 翻译
3. `NCFGR = CLK_DIV32 | BIG`
4. 显式 32 位 DMA mask
5. IER 加 `0xE000` delay 位
6. 先 `IDR = 0xffffffff` 全清
7. DMA 窗口（厂方参数 `PA - 0x20000000`，1 MiB）
8. RX 描述符内存里的缓冲区地址翻译
9. RIU replay（RX 描述符格式 + MII 模式）
10. 直接调用厂方 `MHal_EMAC_Power_On_Clk()`
11. 直接调用厂方 `MHal_EMAC_HW_init()`
12. `CONFIG2` 的 `EMAC_POWER_UP` + `CONFIG3` 的 `SOFTWARE_DESCRIPTOR_ENABLE`

## 下一步建议

**在 `at91ether_open` 内部加黑匣子探针逐条定位** ✓ —— 已知它曾经能走完
`at91ether_start` → `phylink_connect` → `netif_start_queue` ✓，现在阻塞在更早的地方 ✓
**障碍**：黑匣子在这些锁死后经常读不到 ✗（需要换更可靠的观测手段 ✓）
