# macb for m7642 —— 工作补丁集（WIP，2026-12-05）

> ⚠️ `linux-git` 的历史在 2026-12-05 16:1x **被拆分过**（每个提交只动一个子系统），
> 所以本文里早些时候写下的 commit 哈希已不是原值；原历史保留在 tag `presplit-2026-12-05` ✓

## 这两个 patch 是什么

从 `linux-git` 的 **HEAD（干净的主线 7.3.5）** 导出的**完整改动集** ✓：

| 文件 | 行数 | 内容 |
|---|---|---|
| `macb-m7642.patch` | 1013 | `macb_main.c` +714、`macb.h` +22、厂方 `mhal_emac_v3.c` +19、`mdrv_emac_v3.c` +9 |
| `macb-m7642-dts.patch` | 43 | DT：`reg` 属性 + `fixed-link` + `phy-mode` |

**这两个 patch 从哪来**：`linux-git` 分支 `m7642-dev`（原 `5g-attempts`）上的五条提交 ✓
`4c0f2edb3`（emac 侧 glue）+ `272a60b8e`（macb 侧）+ `b9b53139e`（DTS）—— 原 `8ef32ce7b` 在
2026-12-05 16:1x 历史拆分后的三段；另有 `05fd33ff6`（厂方 trace 钩子）与 `6d8520bcc`
（照抄厂方使能尾部，仍死）✓ 合起来从 `4c0f2edb3^..6d8520bcc` 导成 `macb-m7642.patch` ✓
**修好之后 squash 成一条正式提交** ✓（原历史在 tag `presplit-2026-12-05`）

**应用方式**（在 `linux-git` 里，或者直接 `git cherry-pick 4c0f2edb3^..6d8520bcc`）：
```sh
git apply baseline/macb-wip/macb-m7642.patch
git apply baseline/macb-wip/macb-m7642-dts.patch
```

## 现在的状态（2026-12-05 09:0x 实测，boot 625）

**冷启动直接绑定（`MSTAR_EMAC=n`）的 `eth0 up` 不再锁死** ✓ —— 这是本轮之前 100% 挂死的那条路 ✓

```
open: enter eth0
xiu32 wr 0x18 = 0x01610000     ← RBQP，翻译过
xiu32 wr 0x1c = 0x21608000     ← TBQP，**没**翻译
open: complete                 ← 走完，之后又活了 100 s
```

**⟹ 仍不通网** ✗ —— 原因是**交给 MAC 的 DMA 地址没做总线翻译**（详见
`Documentation/mstar/m7642/notes/06-ethernet.md` 的 09:0x 一节）✓

## 本轮的根因（★ 记牢）

**厂方写寄存器从不拆半字** ✓：

* `mhal_emac_v3.h:37` 无条件 `#define XIU32_MODE`；
* `MHal_EMAC_ReadReg32()`：`<0x100` 走 XIU32，否则走 XIU16（**读有分支**）；
* `MHal_EMAC_WritReg32()`：**没有分支**，永远一次 32 位写进 XIU32 `0x1F3A4200` ✓。

而这份补丁此前把**所有写**都拆成两个 16 位半字走 XIU16 ✗ ⟹ `RBQP`/`TBQP` 会被撕裂 ⟹
MAC 从野地址 DMA ⟹ MIU 解不出 ⟹ AXI 周期永不完成 ⟹ **bus lockup**（无 panic、tick 停）✓

现在：`offset < 0x100` 的写改成一次 `writel`（XIU32）✓，读保持原样 ✓。

## 已排除的（13 项，都有实测）

1. `m7642_alloc_linear` 替代 `dma_alloc_coherent`
2. `RBQP`/`TAR` 寄存器地址 `- 0x20000000` 翻译（**对的**，但现在只覆盖了这两个）
3. `NCFGR = CLK_DIV32 | BIG`
4. 显式 32 位 DMA mask
5. IER 加 `0xE000` delay 位
6. 先 `IDR = 0xffffffff` 全清
7. DMA 窗口（厂方参数 `PA - 0x20000000`，1 MiB）
8. RX 描述符内存里的缓冲区地址翻译（在 at91 路径里做过；GEM 路径没有）
9. RIU replay（RX 描述符格式 + MII 模式）
10. 直接调用厂方 `MHal_EMAC_Power_On_Clk()`
11. 直接调用厂方 `MHal_EMAC_HW_init()`
12. `CONFIG2` 的 `EMAC_POWER_UP` + `CONFIG3` 的 `SOFTWARE_DESCRIPTOR_ENABLE`
13. `CFG4` 的 `TX_V6_CHECKSUM_ENABLE`

## 下一步

**把 `TBQP`、RX 缓冲区地址、TX skb 地址全部变成总线地址（`PA − 0x20000000`）** ✓
两条路：DT `dma-ranges`（推荐）或逐处手工翻译。详见 HANDOFF.md 第八节 ✓

## 观测手段（已经解决，别再盲试）

补丁里的 `m7642_bb_log()` 把 `open` 的每个阶段和 10 种关键寄存器写记进 **eMMC 黑匣子** ✓，
能活过 bus lockup ✓。读法：`tools/host/bb-read.sh`（锁死后 `powercycle` → Android → 读）✓
⚠️ `probe` 阶段的 `bb_log` 是哑的（黑匣子 `late_initcall` 才打开文件）✗
