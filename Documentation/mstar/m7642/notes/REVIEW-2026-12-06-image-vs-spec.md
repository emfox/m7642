# 静态回顾：当前镜像 vs 规范 / 文档 / 厂方源码

> 时间：2026-12-06 23:1x。触发原因：用户要求"静态回顾一下，现在的镜像版本是否严格按规范和文档实现，有没有写错的或飘移"。
> 方法：读全 `mstar-gflip.c` / `mstar-pnl.c`，对照 `reference/m7642-hal/`（m7642 GPL）、
> `display-vendor-seq.md` §4/§5、`HANDOVER.md` §六、`RULES.md`、`WORKFLOW.md`；
> 用 `ws.sh status` 与 git 历史核对"镜像里到底是什么"。

## 0. 一句话

三件事：**（1）** 磁盘上的镜像比源码旧（已重新构建，但还没重新打包）；
**（2）** 驱动里有一条 trigger 写**用错了实例 bank**（已修）；
**（3）** 今晚最重要的那条结论——"面板不读 GOP 缓冲"——**建立在一个不干净的实验上，需要重做**。

---

## 1. 镜像 vs 源码：**不只是"旧"，而是"没有对应提交"**

先把时间线钉准（三处独立证据）：

| 证据 | 指向 |
|---|---|
| 板侧 dmesg 有 `mstar-gflip: osd: gop2 serves mux0, raised bit15` | 跑的模块**含** `osd_mux_enable()` |
| 板侧 `0x1F241000 = 0x4808`（bit11 **置位**）| 跑的模块 `enable()` 是**置**透明色位 ⟹ **早于** 22:50 的修正 |
| `git show 4dfe7e721:…` 里 `osd_mux_enable` 出现 **0 次**；`67ed97948` 里出现 2 次 | 22:36 的提交没有 OSD；22:50 的提交才有 |

⟹ 板子上跑的是：**`4dfe7e721` + 一份未提交的 OSD/trigger-bank 补丁**，构建于 22:43（kimage `4bb456f8`）。

**这就是问题所在**：那个源码状态**从未被提交**。22:50 的提交 `67ed97948` 把"OSD 使能 + trigger 改 bank0 + 透明色清位"三样**一起**打了进去，
所以**没有任何一个 commit 对应 22:43 那块二进制**。按 `RULES.md` §11.1（"镜像层面的单变量要靠 `git status` 干净来保证"），
这一发是**脏树构建**，不可从 git 复现。

| 项 | 值 |
|---|---|
| 板子上跑的 | 22:43 构建（脏树）= `4dfe7e721` + 未提交的 OSD/trigger 补丁，image `df572210` |
| git 里最接近的状态 | `4dfe7e721`（缺 OSD）或 `67ed97948`（多透明色修正）—— 都不是它 |
| 当前 HEAD | `50314d09d`，kimage `56cbfa03…`，**从未上过机** |
| ⟹ 结论 | 要复现今晚那一发，必须 `git checkout 4dfe7e721` 再手工打 OSD 补丁；否则**永远只能测到"另一个版本"** |

> **但有一点要说清楚**：三项厂方改动（`mdelay(1)` / `MUX_TRIGGER` / `Fire` 提交位）**确实被测到了**
> —— 它们都在 `4dfe7e721` 里，且 dmesg 与寄存器读数都证明跑的就是那份。
> T1 的负结果（全做了仍不上屏）**有效**。
>
> 没被测过的只有三样：透明色清位（只手写寄存器验过，效果相同）、trigger 去重、
> 以及**当前 HEAD 的任何构建**。

### 1.1 流程上要补的一刀

`ws.sh build` 只校验基线只读与 `INITRAMFS_SOURCE`，**不检查内核树是否干净**。
今晚正是因为这条缺口，产出了一块"有产物、无提交"的二进制。建议在 `ws.sh build` 里加一行：
内核树 `git status --porcelain` 非空时，把状态写进 `out/.meta`（至少留痕），或直接拒绝。

## 2. 驱动 vs 厂方源码：逐项

| # | 项目 | 厂方（出处） | 我们 | 判定 |
|---|---|---|---|---|
| 1 | 使能前 `mdelay(1)` | `mdrv_gflip.c` 恢复流程，附"否则抓到垃圾"注释 | `enable(on)` 里 `if (on) mdelay(1)` | ✓ |
| 2 | mux trigger | `WriteGopReg(0x0,0x0,0x7c,BIT14)` = **`0x1F2405F0`** | **初版 `probe()` 里写成 `bank_global`（gop2 → `0x1F2411F0`）**；本轮又加了一份正确的 | **✗ 已修**（去重，统一走 helper 写 bank 0）|
| 3 | 提交位 | `Fire()`：gop0..3 = bit12..15 @ `0x5FC`；gop4 = bit4 @ `0x5F0` | `commit_bit = 12+inst`；`<4` 走 `0x5FC`，否则 `0x5F0` | ✓ |
| 4 | 提交方式 | `SetFlipToGop` 脉冲 FWR（bit9）；`Fire()` 置 ack 位 | 两者都有（`commit()` 脉冲 FWR，`fire()` 置 ack）| ✓ 厂方也是两条并存 |
| 5 | 透明色 | `_HAL_GOP_GWIN_Enable` **清** CTRL0 bit11 | 原来**置**，现在清 | ✓（今晚实测无画面效果，但方向已对）|
| 6 | 窗口格式 | `SetGwinInfo` 的 `fmt` 查表：5→4B/px、9→2B/px | `fmt = bpp==2 ? 9 : 5` | ✓ 与 mboot 的 16bpp 一致；**但与 Android 可见配置（`0x51`=fmt5）不同**——因为 DT 的 chosen framebuffer 是 `r5g6b5`。这是**有意偏离，文档里没写理由** → 已记在此 |
| 7 | HEND/PITCH 对齐 | `al(v, 32/bpp)`（16bpp 按 16 向上对齐）| 直接写原值 | ⚠ 一般宽度会差几像素；1920 恰好对齐，所以本次无影响 |
| 8 | RING size | `bpp*(VEND−VSTR)*al(PITCH,unit)` | `pitch*height*bpp` | ✓ 等价（1920×1080×2 = `0x3F4800`）|
| 9 | StretchWin | `0x30←srcW>>1`、`0x31←srcH` | `width/2`、`height` | ✓ |
| 10 | 缩放比 | `ceil(src<<12 / panel_active)` | `DIV_ROUND_UP(width*4096, panel_w)` | ✓（实测 `0x800`/`0x800`）|
| 11 | HS_PIPE | 每个实例按 `HStart + mux*6 + 0x7C` 写 | **不写**（`__maybe_unused`；注释说明曾经两次挂机）| ⚠ **已知缺口**：厂方公式在本机给 `0x124`，而 mboot 留的是 `0x1FF2`（boot 路）/ `0x011c`（recovery 路）⟹ 公式与实测不符，需单独实验 |
| 12 | OSD mux 使能 | `InitGopPart`：按 `GOP_MUX` 置 `bit(15−mux)` | `osd_mux_enable()` 同逻辑 | ✓ 今晚日志：`gop2 serves mux0, raised bit15` |
| 13 | 翻转触发 | vsync 中断 + 双缓冲 bank 切换 | 60 Hz hrtimer，**地址在 A 与 A±1 像素间交替** | ⚠ 设计妥协：**一半的帧图像整体偏移 1 像素**，且首列像素被破坏。它会污染"画面是否正确"的判断 |
| 14 | `GOP_INT` 写 | 风格为 RMW | `gop_write16(G_INT, VS_EN)` **裸写** | ⚠ 会覆盖 VS 状态位等；`flow §79` 记过读回 `0x8902`，裸写有风险 |
| 15 | `CTRL0` bit14 写入 | 一处 | `set_dst_op0()` 与 `probe()` **重复写两次** | ⚠ 无害但冗余 |

## 3. 与规范/工作流的一致性

| 规范 | 要求 | 现状 |
|---|---|---|
| `RULES.md` §4 | 构建只走 `ws.sh` | ✓ 全程 `ws.sh build/image/status` |
| `RULES.md` §8 | 上机前 `preflight.sh` PASS | ✓ 22:43 那次 PASS |
| `BASELINE-STANDARD` | 基线存档只读 | ✓ `baseline/base003` 未被改动 |
| `RULES.md` §11 | 改完先编译干净（0 error/warning）| ✓ 三次构建均 0 warning 0 error |
| 仪器回归 | `/init` 不许随意改 | ✓ 与基线 `init.c` 仅差 **3 个空行**；`init` 二进制指纹 `4140642593ed` 与 `base003/fingerprints.txt` 记录一致 |
| `SESSION-HANDOVER` §5.3 | 模块 scp 到 `/root` 再 `insmod` | ✓ 与本次做法一致（未用 `push-kmods.sh`，属可选路径）|
| **`RULES.md` §4 硬约束** | `CONFIG_INITRAMFS_SOURCE` 只能指向工作区 | ⚠ **基线归档本身不符**：`baseline/base003/kernel/config.used` 里是 `"/home/emfox/coding/w250-initramfs"`。工作区里被 `ws.sh` 改对了，但任何人从归档直接复现都会踩坑 → 建议 `base004` 里修掉并写进 `META` |

## 4. 我这两小时里说错的三处（自纠，都影响结论）

1. **"`MUX_TRIGGER` 从来没写过"** —— 错。初版提交 `e54f50b08` 的 `probe()` 里就有
   `gop_set16(g->bank_global, 0x7c, 0x4000, 0x4000)`，只是落在 **gop2 的 global bank（`0x1F2411F0`）**，
   不是厂方的 `0x1F2405F0`。正确说法是"写过，但写错了实例 bank"。
2. **"两条黑竖条来自 `mstar-pnl` 的周期提交，与那个字节无关"** —— **不成立**。
   竖条是**持续态**；"改回 0 后竖条仍在"只能说明它不是**电平敏感**的，
   不能排除"该字节的一次写入把某个状态锁存了"。需要"改回 0 之后再触发一次提交"才判得动。
3. **"面板不读 GOP 缓冲（T2 判死）"** —— **结论需要重做**。T2 时 `mstar-pnl` 已加载，
   它每 16 ms 重放 237 条 `Hal_SC_sw_db`（页 `0x1F260/261/262/267`）。
   严格说 T2 不是"只改内容、寄存器不动"。**必须在未加载 pnl 的条件下重做**，结论才算数。
   （好消息：静态核对过 `sw_db` 表**不包含** `0x1F260018` / `0x1F264040` / `0x1F2405F0` / `0x1F201754`，
   所以两个模块没有直接抢同一批寄存器；但 pnl 改动的是同一条显示链路的其它部分。）

## 5. 待办（按优先级）

| 级别 | 项 | 代价 |
|---|---|---|
| **P0** | 不加载 `mstar-pnl` 重做"只改内容"实验（`rmmod mstar-pnl` 即可停定时器，`CONFIG_MODULE_UNLOAD=y`）| 一次上机，约 2 min |
| **P0** | 修后的树重新 `ws.sh image disp1` 再上机（当前镜像与源码不一致）| 1 min |
| **P1** | 把 DT 的 `mstar,gop-instance` 从 2 改成 **0**（Android 实际用的实例 / 厂方 `mstar_fb_probe` 走的实例），做一次对照 | 一次构建 + 一次上机 |
| **P1** | 竖条归因：改回槽位 0 后**再触发一次提交**，看是否消失 | 一次上机 |
| **P2** | `G_INT` 改 RMW；`HEND/PITCH` 按 `al(v,32/bpp)` 对齐；删除重复的 `CTRL0` bit14 写 | 纯代码 |
| **P2** | `HS_PIPE` 的厂方公式（`0x124` vs 实测 `0x1FF2`/`0x011c`）单独实验，不混在显示主线 | 需专门一发 |
| **P2** | 翻转定时器的 ±1 像素抖动：改成"每帧改 ring/提交位"或等 vsync，避免污染画面判断 | 纯代码 + 一次上机 |
