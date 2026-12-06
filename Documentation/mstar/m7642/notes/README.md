# notes/ —— 历史记录归档

**这里的东西大部分已经过时。** 它们是过程记录，不是现状说明。

## 想知道现状，读顶层这几个（顺序即优先级）

| 文件 | 作用 |
|---|---|
| [`../RULES.md`](../RULES.md) | 动手前必读（唯一规则文件） |
| [`../TODO.md`](../TODO.md) | 当前任务与下一步 |
| [`SESSION-HANDOVER.md`](SESSION-HANDOVER.md) | **显示线的交接**：现状、已确立、不要重试、缺口 |
| [`DISPLAY-OPTIONS.md`](DISPLAY-OPTIONS.md) | **显示线归档之后的"还剩什么可能"**：矛盾清单 + 未试项 + 最小实验序 |
| [`PAUSE-2026-12-07-display.md`](PAUSE-2026-12-07-display.md) | ⛔ **显示线暂停交接（一页纸）**：8 条确定事实、已排除清单、阻塞条件、三条解锁途径、板上已备好的实验 |
| [`DISPLAY-CONCLUSION-2026-12-07.md`](DISPLAY-CONCLUSION-2026-12-07.md) | 通宵 38 轮的完整收敛结论（含 FWR/帧标志/洋红=无效信号等）|
| [`gop-enable-protocol.md`](gop-enable-protocol.md) | **厂方 m7642 GPL 源码里的使能/提交协议**：`MUX_TRIGGER` 地址、提交位映射、使能前 1 ms |
| [`../HANDOVER.md`](../HANDOVER.md) | 总体交接：板子访问、两条启动路、U 盘救援、寄存器地图 |
| [`../WORKFLOW.md`](../WORKFLOW.md) | 工作区与工作流规范、`ws.sh` |
| [`../BASELINE-STANDARD.md`](../BASELINE-STANDARD.md) | 基线标准、G0–G6 闸门、禁止事项 |
| [`../baseline.md`](../baseline.md) | **当前基线 `base003`**（`CONFIG_MODULES` 关着，见下） |
| [`../index.md`](../index.md) | 索引 |

> ⚠ **做显示必须自带 `CONFIG_MODULES=y`**：`base003` 的 `CONFIG_MODULES` 是**关**的
> （见 `baseline.md` 的 initramfs 一节："无 `.ko`"）。显示实验需要 `.ko`，
> 因此从 `exact1` 派生工作区并显式 `ws.sh set <ws> CONFIG_MODULES=y`；
> 而**改动 `CONFIG_MODULES` 之后必须重建并重刷 p8**，否则 `.ko` 报 `this_module section size must match`
> （`SESSION-HANDOVER.md` §6.1）。

## 这里有价值的（按用途）

| 文件 | 里面有什么 |
|---|---|
| `emmc.md` | eMMC 移植的完整历程。**注意**：多处结论已被更正，更正段落写在原文之后 |
| `static/L-ext4-path.md` | ext4 挂载的四个"假障碍"与三处被推翻的结论 —— **`CONFIG_QUOTA` 那条在这里** |
| `static/N-wifi-miu.md` | WiFi 移植与交接页冲突的分析 |
| `static/O-instrument.md` | 观测手段（黑匣子、报告页、DRAM 落盘） |
| `confirmed-facts.md` | 按时间的完整工作日志（408 节），**最权威的原始记录**，但很长（930 KB）|
| `BASELINES.md` | 早期基线的指纹与判据 |
| `baseline-history.md` / `TODO-history.md` | 被取代的基线与任务清单 |
| `display-android-flow.md` | 18 轮自主推进的逐条实测记录 §1–§69（**含三次自我误判的更正**）|
| `display-write-path.md` | 更早的 90 节 GOP 层实验史 §1–§93（含 18 处自更正）|
| `display-vendor-seq.md` | 2026-12-06 反汇编取证：厂方 probe/pan_display/GFLIP 序列、mux 映射更正 |
| `display-android-report.md` | 结题报告（归档时的结论，注意 `DISPLAY-OPTIONS.md` 对其两处前提的更正）|

## 已知过时的结论（不要再引用）

| 结论 | 状态 |
|---|---|
| "2.4G 数据面已打通" | 只在 2026-12-03 18:4x 成功过一次；AP 会拒绝电视自己的 MAC，必须 `mac_addr=1` |
| "`rw` 挂载会挂死，必须 `ro`+`noload`" | **错** —— 真因是内核缺 `CONFIG_QUOTA`/`QFMT_V2`/`QUOTA_TREE`（2026-12-04 20:1x 实测 `rw` 可用）|
| "`MACB=m` 起不来" | **错** —— 是 `INITRAMFS_SOURCE` 指向了可变目录导致的假结论 |
| "基线内核源码不在任何分支里" | 部分成立：`exact1` 的 `init.c` 编不过，但 `m7642/initramfs/init.c` 是对的 |
| "SC 的输入源寄存器 `0x1F205xxx` 地址不存在" | **错** —— 该区间因"读即挂总线"从未进过真值表；见 [`DISPLAY-OPTIONS.md`](DISPLAY-OPTIONS.md) §2-③ 与 §4 |
| "显示驱动路径是 RPC，静态抽不出写序列" | **对 `mik.ko` 之外的 HAL 层不成立** —— `HAL_SC_ip_set_ipmux` 等是普通 `ldrb/strb`；见同上 §4 |
| "可见图层 = mux2、可见实例 = GOP0" | 已被 `display-vendor-seq.md` §2/§3 更正（`bit = 15 − opMux`、mux→gop 绑定在 `GOP_MUX`）|

**看到 `notes/` 里的结论与顶层文件冲突时，以顶层为准；但顶层文件内部冲突时，先看 `DISPLAY-OPTIONS.md` §1 的时间线。**
