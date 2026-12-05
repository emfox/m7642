# `linux-git` 分支清理记录（2026-12-05）

> 📝 **2026-12-05 16:2x 追加**：唯一剩下的那条分支 `5g-attempts`（名字来自当年的 WiFi 5G 实验）
> **已改名为 `m7642-dev`**，commit 不变（`6d8520bcc`）。本文以下内容保留当时的分支名原样 ✓

> ⚠️ `linux-git` **没有我们自己的远端**（只配了 `torvalds/` 与 `gregkh/` 两个上游镜像），
> 所以它里面的东西**只有本机一份**。这份记录就是为了让"删掉的分支曾经指向哪个 commit"
> 在仓外也有一份 ✓

> ⚠️ `linux-git` 的历史在 2026-12-05 16:1x **被拆分过**（每个提交只动一个子系统），
> 所以本文里早些时候写下的 commit 哈希已不是原值；原历史保留在 tag `presplit-2026-12-05` ✓

## 清理后

```
HEAD = 5g-attempts @ `6d8520bcc`   （工作区干净，stash 1 条）
```

只有一条分支了。`5g-attempts` 之上 200 条提交，起点 `988117cc1`（Linux 7.3.5）。

## 删掉的 8 条：判据与去向

每一条的 tip 都先打了 tag `arch/<branch>` ✓（tag 是本地对象，删分支不影响它们）。
**没有一条还带着"只在它上面"的活** —— 逐一核对过：

| 分支（已删）| tip | 日期 | 判定 | 依据 |
|---|---|---|---|---|
| `m7642-7.3.5` | `64634004d` | 11-26 | **祖先**，可直接删 | 完全被 `5g-attempts` 包含 |
| `m7642-usb-upstream` | `a21497948` | 11-29 | **祖先**，可直接删 | 完全被包含 |
| `m7642-net-cleanup` | `70b92dbf9` | 12-04 | **旧，内容已重做进 HEAD** | 4 条 5 GHz mt76 的工作，在 HEAD 里以 `b961b2c03`（"channel_band/band_idx … no_calib … dump management frames"）等重做 ✓ |
| `layout-test` | `8688226be` | 11-29 | **旧，已重做** | 它做的"把 mci 绝对地址调试通道移出驱动"，HEAD 有 `195934ecb`/`12d421155`（"re-remove the absolute-address diag writes"）✓ |
| `m7642-macb-clean` | `abf37d5ed` | 12-04 | **旧（macb 前身）** | 被 `5g-attempts` 的 macb WIP 取代；HEAD 缺 bindings 之类是因为它更旧 |
| `m7642-macb-spike` | `8687604c1` | 12-04 | **旧（macb spike）** | 同上，26 条 `wip(macb)` 已被 WIP 线吸收 |
| `m7642-usb-mstar` | `254c5bbd8` | 11-26 | **旧** | HEAD 已有 `mstar,m7642-ehci.yaml` 等 bindings（HEAD 1 个 / 该分支 0 个 ⟹ HEAD 更新）✓ |
| `m7642` | `7cffb4def` | 11-23 | **最老的一条线（Linux 7.3 重基期）** | 1948 个文件差异，早已被后续线取代 |

**没有一条需要 merge 或 rebase** —— 它们承载的工作都已经以另一种形式在 `5g-attempts` 里了 ✓

## 保留的 stash

```
stash@{0}  WIP on m7642-macb-spike: 00d92fbcf
           drivers/net/ethernet/cadence/macb_main.c  +10 -1
```

内容是**一个诊断实验**：4 KB 的 `m7642_pad[]`，用来验证"镜像尺寸/布局影响早期启动"那个假设
（注释里写着：只差一个函数指针的两份构建，一份四跑四起、另一种死在 eMMC init 的 8.5 ms）。
不是要合入的活，留着当证据；要不要 drop 由人决定 ✓

## 关系提示

* `base003` 的 **198 条补丁 = HEAD~2**（最后一条是 `0198 … bblog: drop the 't: ' dmesg mirror`，
  = `f91628b65`）。此后新增的两条是诊断/WIP：
  ``05fd33ff6``（厂方 `WritReg32` trace 钩子）、``6d8520bcc``（照抄厂方使能尾部，仍死）。
  ⟹ **复现 base003 得到的就是当时上机验过的状态** ✓
* 建议：给 `linux-git` 加一个自己的 fork 远端，把 `5g-attempts` 推上去；否则它始终只有本机一份 ⚠️
