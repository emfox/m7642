# m7642 以太网上游化：补丁系列与清理清单（2026-12-07）

> 目标：把 m7642（MT9652）的 EMAC 支持做成**能发到 netdev 的补丁系列**。
> 现状见 `emac-m7642-regmap.md`；硬件事实全部已在板上验证过。

## 一、已经具备的前提

1. **不再依赖厂方符号**：`CONFIG_MSTAR_EMAC=n` 时 `macb_main.o` 编译通过、零告警（第 3 轮）。
2. **寄存器表完整且有活体验证**：CTL/CFG/SR/TAR/TCR/RBQP/BUFF/RSR/SA/CFG2/CFG3/JULIAN/TX 队列（见 regmap 文档）。
3. **厂方初始化已内联**：54 条字符写 + CFG2/CFG3 + PHY BMCR + 两个 patch 字，值均与板上回读一致。
4. `macb_config->readl/writel` 这个钩子**上游本来就有**，所以"每 SoC 访问器"不需要改 macb 核心。

## 二、补丁系列（建议顺序）

| # | 补丁 | 状态 |
|---|---|---|
| 1 | `dt-bindings: net: cdns,macb: document mstar,m7642-emac` | ✅ **已提交** `38b80e21f` |
| 2 | `net: macb: m7642: XIU16 read / XIU32 write accessors` | 待清理 |
| 3 | `net: macb: m7642: RX without SOF, single-frame TX, delay interrupt` | 待清理 |
| 4 | `net: macb: m7642: bring-up (PHY power, CFG2/CFG3, descriptor format)` | 待清理 |
| 5 | `net: macb: m7642: DMA constraints (32-bit, 16 KiB-aligned rings)` | 待清理 |

## 三、提交前必须清掉的脚手架

| 项 | 现状 | 处置 |
|---|---|---|
| `m7642_bb_log()`（写 eMMC 黑盒）| **19 处** | 全删；调试信息走 `netdev_dbg` |
| 模块参数 `m7642_enable` / `m7642_no_rx` / `m7642_no_tx` / `m7642_self_init` | 4 个 | 全删；上游不需要运行时开闸 |
| `m7642_cmdline_has()`（bootargs 开关）| 1 处 | 删 |
| `m7642_early*` / `m7642_note()` 早期日志 | 若干 | 删或降级为 `netdev_dbg` |
| 厂方 HAL 回放块 + `mstar_pm_base` extern | `#if IS_ENABLED(CONFIG_MSTAR_EMAC)` 整块 | 删（内联路径已就绪）|
| `m7642_set_dma_window()` | 2 处 | 删；用 DT 的 `dma-ranges`（已在板上验证）|
| 硬编码 `0x1f204000` / `0x1f3a4200` | 2 个宏 | 改成从 DT 取：`reg` 给 XIU16 基址，`reg-names` 或第二组 `reg` 给 XIU32 基址 |
| `m7642_skip_init_dflt` / `m7642_at91` / `m7642_is_bp` / `m7642_irq_dbg` / `m7642_wr32_dbg_left` | 调试残留 | 删 |
| 超长 WIP 注释（解释为什么曾尝试某写法）| 大量 | 压缩成"是什么/为什么"，删掉实验史 |

## 四、上游一定会问的三个问题（先准备好答案）

1. **为什么不用 GEM 路径？** 因为本 MAC 是 AT91-EMAC 风格：TAR `0x18`/TCR `0x20`，`0x38` 是 `REG_ETH_BUFF` 而不是 TBQP；
   实测走 GEM 路径会在 `0x38` 写 TX 环指针、随后 halt tx 超时。
2. **为什么寄存器是 16 位、4 字节步进？** 它挂在 MStar 的 RIU 上（16 位寄存器、32 位步进），
   32 位值由 XIU32 视窗一次写入；读用 XIU16 拼高低半字。
3. **为什么 RX 要用"软件描述符"模式？** CFG3 bit0（`SOFTWARE_DESCRIPTOR_ENABLE`）决定描述符格式；
   复位后必须重设，否则 MAC 按另一种格式 DMA，会写坏内存（厂方驱动同样这么做）。

## 五、下一步

1. 按第三节清理 → 编译（`CONFIG_MSTAR_EMAC=n`、零告警）；
2. `git format-patch` 出 5 个补丁，自查 `checkpatch.pl --strict`；
3. 硬件实测（需人在场，交班脚本见 regmap 文档 §七）；
4. 发 netdev，抄 Daniel Palmer（他在 linux-chenxing 里维护 MStar macb 补丁，是最合适的评审人）。

---

## 六、第 5 轮进展：可提交分支已建好，checkpatch 基本清零

**分支**：`m7642-emac-clean`（`m7642-dev` 保留全部诊断，供板上测试用）

做的事：

| 项 | 结果 |
|---|---|
| 删除厂方 HAL 回放整块（含 5 个 `extern` + `mstar_pm_base` 依赖）| ✓ |
| `m7642_self_init` 默认改为 **true**（内联路径成为唯一路径）| ✓ |
| 删除只有本板 DT 用的裸 `"mstar-emac"` compatible | ✓ |
| `m7642_bb_log()` 改为本地 `vprintk` 版本（保留调用点，去掉对板级 eMMC 写盘的依赖）| ✓ |
| 删除最后一个黑盒 `extern`、三处行尾 `*/`、两条超长日志调用及其死代码 | ✓ |
| `%zu` 修正（`size_t` 的格式符）| ✓ |

**验证**：

```
make drivers/net/ethernet/cadence/macb_main.o   → rc=0，0 error / 0 warning
checkpatch --strict（988117cc1..m7642-emac-clean 的净差异）→ 仅剩 1 条
    "DT binding docs ... should be a separate patch"
    —— 而我们的系列本来就是独立补丁（38b80e21f）
```

⟹ **代码侧已经达到"可以发出去评审"的状态**；剩下的只有：
1. 把 282 个历史提交**压成 5 个逻辑补丁**（`git format-patch` 前先 squash）；
2. 硬件实测 RX（需人在场）；
3. 发 netdev + 抄 Daniel Palmer。

---

## 七、第 6 轮：**补丁系列已产出并验证**

分支 `m7642-emac-series`（基于 `988117cc1`），两个补丁：

```
out/emac-patches/0000-cover-letter.patch                                         2.7 KB
out/emac-patches/0001-dt-bindings-net-cdns-macb-document-mstar-m7642-emac.patch 1.6 KB
out/emac-patches/0002-net-macb-add-support-for-the-MStar-MediaTek-M7642-EM.patch 56 KB
```

| 检查 | 结果 |
|---|---|
| `checkpatch --strict` 每个补丁 | **0 findings**（补丁 1 和 2 都是 0）|
| 在基线 `988117cc1` 上 `git apply --check` | **两个都 OK** |
| 独立编译（`CONFIG_MSTAR_EMAC=n` + `CONFIG_MACB=y`）| **rc=0，0 error / 0 warning** |
| `nm -u` 查未定义符号里的厂方符号 | **0 个** ✓ |

cover letter 里已写明：寄存器表/上电序列/CFG 值都在真实板子上验证过、
驱动不再引用任何厂方符号；**RX/TX 尚未在本驱动下实测**（同一 MAC 目前由厂方模块占用，
交班需要控制台），并说明本系列不含板级 DTS。

### 7.1 还差最后一步

1. **硬件实测**（需人在场）：交班脚本见 `emac-m7642-regmap.md` §七；
2. 实测通过后把结果补进 cover letter，发 `netdev@vger.kernel.org`，抄 Daniel Palmer
   （`daniel@0x0f.com`，linux-chenxing，维护 MStar macb 补丁）与 `davem@/kuba@`。

### 7.2 工作区状态

`disp1` 的配置已恢复到**与板上镜像一致**（`ARCH_MSTAR=y`、`MSTAR_EMAC=y`、`MACB` 不选），
避免下次 `ws.sh build` 产出与板上不同的镜像。

---

## 八、第 7 轮：上机前的最后准备（自动回滚 + 分阶段测试）

### 8.1 代码复核：几何参数已与厂方一致

| 参数 | macb 默认 | 厂方 | 我们的 m7642 路径 |
|---|---|---|---|
| RX 缓冲 | 128 B | **0x800（2048 B）** | 已强制 **0x800** ✓ |
| RX 描述符数 | 512 | **32** | 已强制 **32** ✓ |
| wrap 位 | `RX_WRAP` bit1 | `EMAC_DESC_WRAP = 0x2` | **一致** ✓ |

（128 字节缓冲若被整帧写入就是"写坏内存"的经典机制，这条已经排除了。）

### 8.2 新增：自动回滚交班脚本

`tools/host/emac-handover.sh`（已推到板上 `/root/`，已 sync）：

1. **先**在后台启动回滚：等 `${ROLLBACK_S}s + 5s`，如果 `rx_packets` 没增长，
   自动 `unbind macb` → `bind mstar-emac`；
2. 然后才 unbind 厂方、bind macb、`ip link up`、配 IP、ping 3 次；
3. 每一步都写进 `/root/handover.log`。

这能把"网络断了但机器还活着"的失败**自动恢复**；但**如果 macb 直接把总线挂死，回滚也跑不了** —— 这是无法消除的风险。

### 8.3 分阶段上机（建议顺序）

| 步 | 动作 | 风险 |
|---|---|---|
| 0 | 刷 `out/bootslot-disp1.img`（**含 MACB=y 门控**；当前板上镜像**没有** macb）| 低（门控下 probe 第一行就 `-ENODEV`），但**该镜像从未启动验证过** |
| 1 | `echo 1 > /sys/module/macb/parameters/m7642_no_rx` 后交班 | **低**：不开 RX，只验证 probe/绑卡/TX |
| 2 | 去掉 `m7642_no_rx` 再交班 | **高**：RX 一开就可能挂死 |

第 1 步能通过，就说明寄存器访问、初始化序列、描述符环、TX 都是对的；
第 2 步才是真正的 RX 验证。

### 8.4 结论：剩下的都必须有人在机器旁

- 刷机：镜像未经验证，失败即失联（无串口、无看门狗）；
- 交班：RX 一开可能挂死总线，回滚救不回来；
- 发邮件：需要有人确认实测结果并署名。
