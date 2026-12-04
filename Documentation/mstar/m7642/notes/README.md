# notes/ —— 历史记录归档

**这里的东西大部分已经过时。** 它们是过程记录，不是现状说明。

## 想知道现状，读顶层这六个

| 文件 | 作用 |
|---|---|
| [`../RULES.md`](../RULES.md) | 动手前必读（唯一规则文件） |
| [`../WORKFLOW.md`](../WORKFLOW.md) | 工作区与工作流规范、`ws.sh` |
| [`../BASELINE-STANDARD.md`](../BASELINE-STANDARD.md) | 基线标准、G0–G6 闸门、禁止事项 |
| [`../baseline.md`](../baseline.md) | 当前唯一基线 `base001` |
| [`../TODO.md`](../TODO.md) | 当前任务与下一步 |
| [`../index.md`](../index.md) | 索引 |

## 这里有价值的（按用途）

| 文件 | 里面有什么 |
|---|---|
| `emmc.md` | eMMC 移植的完整历程。**注意**：多处结论已被更正，更正段落写在原文之后 |
| `notes/static/L-ext4-path.md` | ext4 挂载的四个"假障碍"与三处被推翻的结论 —— **`CONFIG_QUOTA` 那条在这里** |
| `notes/static/N-wifi-miu.md` | WiFi 移植与交接页冲突的分析 |
| `notes/static/O-instrument.md` | 观测手段（黑匣子、报告页、DRAM 落盘） |
| `confirmed-facts.md` | 按时间的完整工作日志（397 段），**最权威的原始记录**，但很长 |
| `BASELINES.md` | 早期基线的指纹与判据 |
| `baseline-history.md` / `TODO-history.md` | 被取代的基线与任务清单 |

## 已知过时的结论（不要再引用）

| 结论 | 状态 |
|---|---|
| "2.4G 数据面已打通" | 只在 2026-12-03 18:4x 成功过一次；AP 会拒绝电视自己的 MAC，必须 `mac_addr=1` |
| "`rw` 挂载会挂死，必须 `ro`+`noload`" | **错** —— 真因是内核缺 `CONFIG_QUOTA`/`QFMT_V2`/`QUOTA_TREE`（2026-12-04 20:1x 实测 `rw` 可用）|
| "`MACB=m` 起不来" | **错** —— 是 `INITRAMFS_SOURCE` 指向了可变目录导致的假结论 |
| "基线内核源码不在任何分支里" | 部分成立：`exact1` 的 `init.c` 编不过，但 `m7642/initramfs/init.c` 是对的 |

**看到 `notes/` 里的结论与顶层六个文件冲突时，以顶层为准。**
