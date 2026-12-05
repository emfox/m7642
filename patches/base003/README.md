# `base003` 的分驱动补丁包（**243 条，8 个桶，每桶都能独立 `git am`**）

从 `linux-git` 的 `988117cc1..HEAD`（`m7642-dev` @ `6d8520bcc`，2026-12-05 由 `5g-attempts` 改名）按**子系统**切开。
**2026-12-05 16:1x 做过一次历史拆分**：原来有 34 条提交跨桶，现已拆成"一个提交只动一个桶"，
所以每个桶都是**独立可应用**的完整序列 ✓（实测见下）

| 桶 | 条数 | 覆盖 |
|---|---|---|
| `01-block-partitions` | 1 | `block/partitions/mstar.c`（MStar mboot 分区表）|
| `02-mmc-emmc` | 44 | `drivers/mmc/{core,host/mstar-mci}` |
| `03-usb` | 21 | `drivers/usb/host`、`drivers/phy/mstar`、对应 bindings |
| `04-wifi-mt76` | 73 | `drivers/net/wireless/mediatek/mt76` |
| `05-emac-vendor` | 27 | `drivers/net/ethernet/mstar/emac` + `drivers/net/{,ethernet/}{Kconfig,Makefile}` |
| `06-macb` | 2 | `drivers/net/ethernet/cadence` |
| `07-arm64-core` | 33 | `arch/arm64/{kernel,mm,include,Kconfig*}`、`kernel/panic.c`、`fs/pstore/` |
| `08-dts` | 42 | `arch/arm64/boot/dts/mstar` |
| **合计** | **243** | 原 200 条 + 35 次拆分 |

## ✅ 每个桶独立可应用（实测，2026-12-05 16:12）

在 `988117cc1` 的干净 worktree 上逐桶 `git am`：

```
01-block-partitions: ✓ (1)
02-mmc-emmc:         ✓ (44)
03-usb:              ✓ (21)
04-wifi-mt76:        ✓ (73)
05-emac-vendor:      ✓ (27)
06-macb:             ✓ (2)
07-arm64-core:       ✓ (33)
08-dts:              ✓ (42)
```

而**拆分前后整树完全一致**（`git diff 870af9bb9` 为空 ✓）⟹ 拆分只重排历史，没改内容 ✓

拆分规则（脚本：`~/coding/m7642-build/work/series/split.py` + `gen2.py`，两处的桶定义必须一致）：

* 每个提交按**文件**归桶，一个提交只留一个桶的文件 ⟹ 跨桶的拆成 N 条
* 第 1 段保留原提交信息；后续段写 `Split of <hash> (part k/n): only the <bucket> files.`
* `drivers/net/{Kconfig,Makefile}`、`drivers/net/ethernet/{Kconfig,Makefile}` 归 `05-emac`
* `arch/arm64/mm/` 归 `07-arm64-core`

## 拆分是怎么做的（已完成，留档）

原来 34 条跨桶（其中 29 条是"驱动改动 + 顺手打开 DTS 的 `status = "okay"`"），以及 5 条真混的
（`8ef32ce7b` 一条就跨 05/06/08）。现在它们被拆成 35 次拆分、共 243 条，规则见上。

`8ef32ce7b` 拆成三段，新的对应关系：

| 原提交 | 现在 |
|---|---|
| `8ef32ce7b`（macb WIP）| `4c0f2edb3`（emac 侧 79 行）→ `272a60b8e`（macb 侧）→ `b9b53139e`（DTS）|
| `dccd766c9`（trace 钩子）| `05fd33ff6` |
| `870af9bb9`（照抄使能尾部）| `6d8520bcc` |

原历史保存在 tag **`presplit-2026-12-05`**（= `870af9bb9`）✓

## 待拆清单（已作废 —— 已经全拆了）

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
