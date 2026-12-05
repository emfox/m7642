# `base003` 的分驱动补丁包（200 条，8 个桶）

从 `linux-git` 的 `988117cc1..HEAD`（= `base003` 之后再加两条 WIP）按**子系统**切开，
每条都是 `git format-patch` 出来的**可直接 `git am`** 的补丁 ✓

| 桶 | 条数 | 覆盖 |
|---|---|---|
| `01-block-partitions` | 1 | `block/partitions/mstar.c`（MStar mboot 分区表）|
| `02-mmc-emmc` | 37 | `drivers/mmc/{core,host/mstar-mci}` |
| `03-usb` | 11 | `drivers/usb/host`、`drivers/phy/mstar`、对应 bindings |
| `04-wifi-mt76` | 64 | `drivers/net/wireless/mediatek/mt76` |
| `05-emac-vendor` | 25 | `drivers/net/ethernet/mstar/emac`（含它自己的 DTS 改动）|
| `06-macb` | 2 | `drivers/net/ethernet/cadence`（WIP：`8ef32ce7b` + `870af9bb9`）|
| `07-arm64-core` | 25 | `arch/arm64/{kernel,include,Kconfig*}`、`kernel/panic.c`、`fs/pstore/` |
| `08-dts` | 35 | `arch/arm64/boot/dts/mstar` |
| **合计** | **200** | = `git rev-list --count 988117cc1..HEAD` ✓ |

归属规则：一个提交若同时碰 `cadence/` 与 `mstar/`，归到 `06-macb`（审阅时就在那儿找）；
其余按"第一个命中路径"归类。**没有未归类的提交** ✓

## ⚠️ 它们是**审阅/提交包**，不是"一次跑通的序列"

实测（在 `988117cc1` 的干净 worktree 上逐桶 `git am`）：

| 桶 | 结果 |
|---|---|
| `01-block-partitions` | **单独可应用** ✓ |
| `02-mmc-emmc` | 到第 21 条失败（`mmc/core: clear the card write cache AFTER mmc_read_…`）|
| `03-usb` | 到第 3 条失败（`phy: mstar m7642 usb2: delete the self-inflicted sweep…`）|
| `04-wifi-mt76` | 到第 2 条失败（`mt76: watch the firmware state register…`）|
| `05-emac-vendor` | 到第 5 条失败（它自带的那条 DTS 改动依赖 `08-dts` 里更早的一条）|
| `06-macb` | 第 1 条即失败（WIP 基于后来的树）|
| `07-arm64-core` | 到第 9 条失败（`restart handler priority`）|
| `08-dts` | 第 1 条即失败（同一条 DTS 被 `05` 更早改过）|

**原因**：真实历史是**按时间交错**的，各子系统的提交互相依赖同一批文件（尤其 DTS 与 Kconfig）。
按桶切开必然丢掉"另一桶里更早的那次改动"。

⟹ **能一次复现的仍然是按时序的 198 条**：`baseline/base003/kernel/patches/0001..0198` ✓
⟹ 这些分桶包用于：**按驱动/模块阶段性提交或送审**（每条补丁本身是干净的 `git am` 材料），
   要变成"整桶可应用"，需要对该子系统做一次 `git rebase -i`/`filter-branch` 到基线上（人工/下一轮任务）✓

## 待拆清单（2026-12-05 决定：**先不拆，驱动完善后逐个拆**）

**34 / 200 条提交跨桶**（同一提交里改了两个以上子系统的文件）。其中 **29 条是同一个模式**：
"驱动改动 + 顺手把 DTS 的 `status = "okay"` 打开" —— 上游惯例是拆成"驱动"+"DTS enable"两提交 ✓
剩下 **5 条是真的混在一起**：

| 提交 | 桶 | 说明 |
|---|---|---|
| `8ef32ce7b` | 05-emac + 06-macb + 08-dts | macb WIP；emac 侧那 79 行（`free_irq`/`close`/两个 helper/导出）送审时应跟 emac 走 |
| `b0985eb19` | 03-usb + 07-arm64 | beacon 的复位幸存副本 + `has_tt` 开关 |
| `9b817c4bf` / `444653ab5` | 02-mmc + 05-emac | DMA 句柄当物理地址的试/撤（mmc 侧只是顺带） |
| `648ec84ad` | 03-usb + 04-wifi | HIF 端点复位实验 |
| `3e26c7b03` | 04-wifi + 05-emac | 把两边既有的未提交探针一起落到 git（纯粹为了 `git status` 干净）|

**拆分配方（每个驱动完善时做一次）**：
1. `git rebase -i` 到该提交，`edit`
2. `git reset HEAD~`，先 `git add` 驱动文件 → 提交；再 `git add arch/arm64/boot/dts/` → 提交（DTS enable）
3. 重生成该桶：`python3 ~/coding/m7642-build/work/series/gen.py`
4. 在 `988117cc1` 的干净 worktree 上 `git am` 该桶验证**能独立应用** ✓

## 与 `patches/2026-12-05/` 的关系

那份是当天三个主题的**增量**（eMMC panic 镜像 / bblog 通道 / WiFi 非 UNI），
这份是**全量按子系统**。查"某天改了什么"用前者，查"某驱动一共动过什么"用后者 ✓
