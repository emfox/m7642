# 交接文档 —— 2026-12-05

> ## ⛔ 已过时（2026-12-08 标注）
>
> **请读 [`HANDOVER.md`](HANDOVER.md)，那是唯一的当前交接文档。**
> 本文是 2026-12-05 的状态快照，里面的"当前阻塞：`/init` 诊断段卡住"、
> "下一步：把交给 MAC 的地址变成总线地址"等结论都**早已完成** ✓。
> 保留它只为追溯当时的判断过程（例如 §五 那两条"血的教训"仍有效）。

---

> 换对话时先读这一份。所有结论都有实测对照 ✓，未验证的标 ⚠️。

> ⚠️ `linux-git` 的历史在 2026-12-05 16:1x **被拆分过**（每个提交只动一个子系统），
> 所以本文里早些时候写下的 commit 哈希已不是原值；原历史保留在 tag `presplit-2026-12-05` ✓

## 一、当前状态一句话

**冷启动的 `eth0 up` 锁死已修掉**（2026-12-05 09:0x ✓）—— 根因是**写寄存器走了 XIU16 拆半字** ✓
**但网络仍不通** ✗ —— 新阻塞是**交给 MAC 的 DMA 地址没做总线翻译**（`PA − 0x20000000`）✓
**⟹ 已经从"必然整机锁死"前进到"能起来、差地址翻译"** ✓

## 二、已验证可用的（两次实测 ✓）

```
eth0  192.168.10.61/24  + IPv6 SLAAC
RX 82790 B / 706 包，0 错误      TX 22949 B / 127 包，0 错误
ping -c 3 192.168.10.1 → 3/3，0% 丢包，0.710~0.774 ms
```

**⟹ 达成过**：macb probe ✓ → `eth0` 出现（`driver=macb`）✓ → `up rc=0` ✓ → `Link is Up 100Mbps/Full` ✓ → ping 通 ✓

## 三、八项必要修复（缺一不可）

| # | 修复 | 缺了会怎样 |
|---|---|---|
| 1 | DT `reg = <0x0 0x1f204000 0x0 0x1000>` | `of_platform_populate()` 跳过节点，无平台设备 |
| 2 | 厂方 `remove` 加 `free_irq()` | IRQ 不释放，macb 拿 `-EBUSY` |
| 3 | `CONFIG_MACB=y` + `PHYLIB=y` + `PHYLINK=y` | `=m` 被 `libphy.ko` 的 120 个未导出符号堵死 |
| 4 | ring 用 `GFP_DMA32` + 16 KiB 对齐 | ring 落到 4 GB 以上，MAC 够不到 |
| 5 | DT `fixed-link`（**必须放在属性之后**）| PHY 能力位读 0，`phy_attach` `-EINVAL` |
| 6 | **`caps = 0`（GEM 路径，**不要** AT91）** | 见第五节 |
| 7 | `RBQP`/`TAR` 减 `0x20000000` | 地址翻译缺失 |
| 8 | 交接脚本 `setsid nohup` + 等 `IFF_UP`（不是 `operstate`）+ 先跑流量 | 会话断 / 脚本卡住 |

## 四、速度问题：**已结案，无需修复** ✓

**SoC = MediaTek MT9652**（`Kconfig` 原文 ✓），**m7642 是其降频版** ✓
[知乎](https://www.zhihu.com/question/575474599)：**MT9652 的网口硬件上只有百兆** ✓

四条证据：Android 原厂 `speed=100` ✓、`mdio_bus/` 只有 `fixed-0`（无真 PHY）✓、
厂方 `EMAC_SPEED_100` 唯一速度常量 ✓、外部资料 ✓

**⟹ macb 的 100 Mbps 与原厂完全一致，是硬件上限** ✓
**⟹ 要更高带宽用 5G WiFi**（该平台 250-300 Mbps ✓）

## 五、重大判断更正（血的教训）

**我曾判定"这颗 MAC 是 AT91RM9200 风格"并切换驱动路径** ✗ ——
**寄存器布局确实像**（`REG_ETH_TAR=0x0C` / `TCR=0x10` 是 `macb.h` 标注 "AT91RM9200 only" 的 ✓），
**但据此切换把本来能 ping 通的配置弄坏了** ✗

**证据**：`46ff809`（GEM，`caps=0`）→ ping 3/3 ✓；加 `MACB_CAPS_MACB_IS_EMAC`（AT91）→ 12 次全败 ✗；
撤掉 → ping 3/3 回来 ✓

**⟹ 这颗 MAC 的 DMA/发送模型是 GEM 的** ✓ —— `TBQP` 在 `0x1C` 就是 TX ring 基址 ✓，
厂方叫它 `REG_ETH_BUFF` 只是命名 ✓
**⟹ 教训：从寄存器表推断功能不够，必须实测** ✓

### 更正二：**厂方写寄存器从不走 XIU16**（2026-12-05 09:0x）✓

13 轮实验都建立在"厂方 `REG_ADDR_BASE = REG_ADDR_BASE_XIU16` ⟹ 全走 XIU16"上 ✗ —— **错** ✓

```c
/* mhal_emac_v3.h:37 —— 无条件打开 */
#define XIU32_MODE

/* mhal_emac_v3.c:145 —— 读**有**分支 */
if (xoffset < 0x100) return ReadReg32_XIU32(xoffset);   /* 一次 32 位 */
else                 return ReadReg32_XIU16(xoffset);   /* 两个 32 位字 */

/* mhal_emac_v3.c:155 —— 写**没有**分支 ⟹ 永远一次 32 位写进 XIU32 */
void MHal_EMAC_WritReg32(u32 off, u32 val) { WritReg32_XIU32(off, val); }
```

**⟹ 厂方对 `NCR`/`NCFGR`/`RBQP`/`TBQP`/`IER`/`SA1B` 全都是一次 32 位写** ✓，
**从不**拆半字 ✓；而我们把所有写拆成两个 16 位半字 ✗

**⟹ 后果**：指针寄存器被撕裂 —— MAC 采到一个既非旧值也非新值的指针 ✓，
DMA 从野地址出发 ⟹ MIU 解不出 ⟹ AXI 周期永不完成 ⟹ **bus lockup**（无 `PANIC:`、tick 停）✓
**⟹ 为什么看着随机**：ring 16 KiB 对齐 ⟹ 高 16 位只在跨 64 KiB 边界时才变 ⟹ 取决于分配落点 ✓

**⟹ 教训：厂方代码里"宏定义"和"实际调用路径"是两件事，要看函数体，不要看宏** ✓

## 六、当前阻塞：**`/init` 的诊断段卡住**（驱动侧已走通）

**2026-12-05 10:2x（boot 628/629，两次一致 ✓）**：冷启动 + 厂方 HAL 作为库（`MSTAR_EMAC=y`，
`of_match` 改成 `"mstar-emac-vendor-helper-only"`）+ `dma-ranges` ✓

```
early: probe: vendor replay done          ← ★ replay 这次真的写到硬件了 ✓
xiu32 wr 0x18 = 0x01610000 (RBQP)  xiu32 wr 0x1c = 0x01608000 (TBQP) ✓
xiu32 wr 0x98 = 0x5432e02c xiu32 wr 0x9c = 0x0000a8eb          ← MAC 地址 ✓
open: complete ncr=0x0/0x0 ncfgr=0x100/0x100 nsr=0x5/0x5      ← 两光圈读数一致 ✓
xiu32 wr 0x00 = 0x0000000c                                    ← RE|TE ✓
link_up: ncr wrote 0xc read 0xc
```

| 项 | 状态 |
|---|---|
| 寄存器写（XIU32 单双字）| ✓ 锁死消失 |
| DMA 地址（`PA − 0x20000000`）| ✓ `dma-ranges` + `TBQP`/描述符一致 |
| 厂方 replay（RIU 模拟块 + 内部 PHY）| ✓ 已确认执行 |
| `NCR` RE\|TE 置位并读回 | ✓ `0xc` |
| `NCFGR` 写 `0x20100` 只读回 `0x100` | ⚠️ 高位没留住（未深究）|
| 中断是否打开 | ⚠️ 必须读 **`IMR`(0x30)** —— `IER` 是 0x28、读回恒 0，别读错 ✗ |
| 发包 | ✗ **一次 TX 都没有**（黑匣子无后续 `TBQP`/`TAR` 写）|
| `/init` | ✗ 60 秒快照 `init state=0 on_cpu=1` ⟹ 在**跑**，卡在 up 之后那段诊断代码 |
| 用户态黑匣子 | ✗ 自 boot 588 起就没再写过 ⟹ 看不到 `/init` 走到哪 ✗ |

**⟹ 驱动侧已经走通，新的拦路点是 `/init` 自己的诊断段 + 用户态黑匣子失效** ✓

## 七、已排除的（16 项，都有实测）

**macb 侧 12 项**：线性分配、`RBQP`/`TAR` 地址翻译、描述符地址翻译、`NCFGR=CLK_DIV32|BIG`、
32 位 DMA mask、IER `0xE000` delay 位、先 `IDR=0xffffffff`、DMA 窗口（厂方参数）、
RIU replay（RX 描述符格式 + MII 模式）、厂方 `MHal_EMAC_Power_On_Clk()`、厂方 `MHal_EMAC_HW_init()`、
`CONFIG2` 的 `EMAC_POWER_UP` + `CONFIG3` 的 `SOFTWARE_DESCRIPTOR_ENABLE`

**厂方 `remove` 2 项**：`free_irq()`、`MDev_EMAC_close()`

**架构 2 项**：运行时交接竞态（本轮排除 ✗）、boot 时绑定（必然锁死 ✗）

## 八、下一步（按优先级）

### 1. **把交给 MAC 的地址全变成总线地址**（`PA − 0x20000000`）✓ —— 这是现在唯一的核心问题

本机总线地址 = 物理 − `MIU0_BUS_BASE`(`0x20000000`) ✓（厂方每一处都这么写 ✓）。
现在只有 `RBQP`/`TAR` 靠 `m7642_writel()` 里特判翻译了 ✓，其余全错 ✗：

| 地址 | 现在 | 应该 |
|---|---|---|
| `TBQP` | `0x21608000` | `0x01608000` ✗ |
| RX 描述符里的缓冲区地址 | `0x216…` | `0x216… − 0x20000000` ✗ |
| TX skb（`dma_map_single` 返回值）| `0x216…` | 同上 ✗ |

**A 方案（推荐 ✓，上游干净 ✓）**：DT 给 `emac` 加一个带 `dma-ranges` 的 bus 节点
（USB 窗口已经这么做过 ✓），让 DMA API 自己翻译 ⟹ `m7642_writel()` 里的特判可整段删掉 ✓
**B 方案（不动 DT）**：每一处边界手工翻译、unmap 时翻回 ✓ —— 容易漏、容易不对称 ✗

### 1b. **厂方 bring-up 的 replay 还没被有效测过** ✓（2026-12-05 09:5x）

前几轮"replay 厂方 `Power_On_Clk()`/`HW_init()` 无效"的结论是**假的** ✗：
那些函数走全局 `mstar_pm_base`，而这个变量由**厂方自己的 `module_init()`** 赋值 ✓；
macb 与厂方同在 `device_initcall` 层、链接顺序 cadence 在前 ⟹ **macb 先 probe 时它是 0** ✗
⟹ 上百条 RIU 写全落到物理地址 0 ⟹ 当场死机、黑匣子都写不出 ✓

**已修**：macb 在 replay 前自行 `ioremap(0x1f000000)` 填好 `mstar_pm_base` ✓（见补丁）

**⚠️ 但 09:3x-09:5x 的三次上机无效**：新工作区 `macb-phy` 用的是 **base001 的原始 initramfs**
（42 文件 / 19 `.ko` / 另一份 `init.c`），而一切成功的对照都在 `rwquota` 那份**裁剪过**的
initramfs 上（24 文件 / 0 `.ko`）✗ ⟹ 不可比 ✗

**⟹ 下一轮**：`rwquota` 的 initramfs + `CONFIG_MSTAR_EMAC=y` + replay ✓
判据：黑匣子里要出现 `probe: vendor replay done` 和 `open: complete` ✓

### 2. 通了之后再做（原有清单仍然有效 ✓）

- `ramoops` 取证 ✓（参数已在 cmdline ✓，`CONFIG_PSTORE_CONSOLE=y` ✓）
- 串口 ✓（最直接，需要硬件 ✓）
- 速度：已结案（第 4 节）✓ —— **不要再试 1000** ✗

### 3. 观测手段已经解决 ✓

黑匣子现在能记 `probe`（⚠️ 只到 `late_initcall` 之后 —— 更早的调用是哑的 ✗）、
`open` 的每个阶段、以及 10 种关键寄存器写 ✓（`m7642_bb_log()`，见补丁）。
**⟹ 下一轮不要再盲改：先看黑匣子，再改一处** ✓

## 九、关键文件与提交

| 路径 | 内容 |
|---|---|
| `baseline/macb-wip/macb-m7642.patch` | **1013 行**，从 `linux-git` 干净 HEAD 导出 ✓ |
| `baseline/macb-wip/macb-m7642-dts.patch` | 43 行（`reg` + `fixed-link` + `phy-mode`）✓ |
| `tools/tv/debian/macb-handover-init` | 自动交接脚本 ✓（已装 Debian 的 `/etc/init.d/` + `/etc/rc2.d/S99`）|
| `tools/tv/debian/macb-handover` | 手动版 ✓ |
| `notes/06-ethernet.md` | **完整对照实验记录** ✓（本轮所有结论都在这里）|
| `notes/09-pitfalls.md` | 118 条坑 ✓ |
| `Documentation/mstar/m7642/wifi-24g/` + tag `wifi24g-2026-12-05` | WiFi 2.4G 配置与现场 ✓；**驱动补丁** `mt7615-non-uni-mcu-ops.patch`（= `linux-git` `78eccc501`）✓ |

**最新提交**：见 `git log -1`（本轮提交 = XIU32 写路径 + 黑匣子探针 + 本文档）✓

**本轮运行记录**：`~/coding/m7642-build/work/rwquota/runs/20261205-090954` ✓
**黑匣子原文**：`~/coding/m7642-build/work/rwquota/logs/bb-091524.txt` ✓

## 十、环境要点（避免重复踩坑）

1. **`linux-git` 有自己的 git** ✓，macb 改动是**五条 WIP 提交**（分支 `m7642-dev`，2026-12-05 由 `5g-attempts` 改名）：
   `4c0f2edb3`（emac 侧 glue）+ `272a60b8e`（macb 侧）+ `b9b53139e`（DTS）—— 这是原
   `8ef32ce7b` 在 2026-12-05 16:1x 历史拆分后的三段；另有 `05fd33ff6`（厂方 trace 钩子）与
   `6d8520bcc`（照抄使能尾部，仍死）✓
   ⟹ `baseline/macb-wip/macb-m7642.patch` 从 `4c0f2edb3^..6d8520bcc` 导出 ✓；
   **修好之后 squash 成一条正式提交** ✓
   原历史保存在 tag `presplit-2026-12-05` ✓

1b. **eMMC 高速化（2026-12-06）** ✓：`m7642-dev` 上另有 4 条提交，已导出成
   [`patches/emmc-speed/`](../../../patches/emmc-speed/)（基点 `d6e45d3a8`）——
   它们只动 `drivers/mmc/host/mstar-mci/`，**不新增任何 CONFIG_M7642_* 开关**：
   `8d3bec0ed`（轮询让出 CPU）→ `56e4ac7ef`（块大小/块数取自请求）→
   `acdc86c98`（删 20 ms 盲等）→ `008a95cf0`（按 `ios->clock` 编时钟）。
   结果：写 16 MiB `conv=fsync` 从 ~96 s → **0.459 s（36.5 MB/s）**，读 12.7 MB/s，
   细节与全部失败尝试见 [`notes/emmc-speed.md`](notes/emmc-speed.md) ✓
2. **`ws.sh build`** 会：删 `m7642-dtb.o`（两个路径 ✓）、编译 `init.c`、清陈旧 `.ko` ✓
3. **`/tmp` 会被清** ✗ ⟹ 中间文件写到 `~/coding/m7642-build/work/` ✓
4. **黑匣子** `tools/host/bb-read.sh` ✓ —— 但**锁死后读不到** ✗
5. **`/var/log/macb-handover.log`** 能存活 ✓ ⟹ 脚本级取证靠它 ✓
6. **板子挂死后**：`tools/host/powercycle` ✓ → 回 Android ✓ → 可 `adb` ✓
7. **BCB 是单次消费** ✗ ⟹ 每次启动前要重写 ✓
8. **`Mstar-emac` 驱动名大写 M** ✓
9. **`operstate` 报 `unknown`** ✗ ⟹ 用 `/sys/class/net/eth0/flags` 的 `IFF_UP`（`flags & 1`）✓
10. **`sshd` 在 `S01`，交接在 `S99`** ✗ ⟹ 交接后要 `service ssh restart` ✓（已加 ✓）

## 十一、WiFi 2.4G（兜底通路，独立成果 ✓）

**驱动根因**：`mt7615/mcu.c` 里 MT7663 的 `dev->mcu_ops` 必须用**非 UNI**（`sta_update_ops`，cmd `0x2aed`）✓
用 `uni_update_ops`（cmd `0x20001`）时这颗 2023-04 固件**永不回应** ✗

**MAC 随机化三处都要写** ✓：`mac_addr=1`（全局）+ `preassoc_mac_addr=1`（全局）+ network 块里 `mac_addr=1`
（AP 拒绝电视自己的 MAC `b8:ab:62:09:23:7c` ✓）

**已知上游 bug**：[openwrt/mt76 #1015](https://github.com/openwrt/mt76/issues/1015) —— 固件级 TX 队列尾指针冻结 ✓
**⟹ 2.4G 关联能成（`COMPLETED` ✓），但四次握手时好时坏（`4WAY_HANDSHAKE_TIMEOUT`）** ✗

## 十二、2026-12-05 15:xx 之后的状态（接这份文档请先看这里）

### 现在可用的东西（都已实测 ✓）

| 项 | 状态 |
|---|---|
| **base003** | 新基线：`/init` 把挂根分区提到一切探测之前 ⟹ `sw_reset()` 走不到 ⟹ 不再 2 分钟自复位 ✓<br>上机判据：Debian 13.8、`/` = ext4 **rw**、PID 1 = sysvinit、eth0 `LOWER_UP`、在线 > 4 min ✓ |
| Debian 启动 | **sysvinit + 标准 rc/startpar**：`sysvinit-core`/`sysv-rc`/`initscripts` 走 **apt**（不入库）✓<br>我们自己的只有 `Documentation/mstar/m7642/boot-sysvinit/{m7642-net,init.m7642}` ✓ |
| 黑匣子 | `/init` 的叙事通过 `printk` → 内核落 eMMC（`bb_drain_kmsg`）；dmesg 也可直接 ssh 读 ✓ |
| 观测 | base003 起来后 **可 ssh、可写、不再被复位** ⟹ 迭代条件比之前好得多 ✓ |

### macb 仍然卡在 RX（精确状态 ✓）

* 开 `RE` 就死；**不开 `RE` 能活 360 s 且 `tx_pkts=9`** ⟹ 死在"第一帧被 DMA 进缓冲区" ✓
* 描述符布局/地址/几何（2048 B × 32）、`0x1c=BUFF=0`、`0x15e` TX 基址、`0x166=0x8020`、
  描述符 cache 清理、`NCFGR` 值**都已对齐或已排除** ✗
* **厂方的使能尾部已逐条照抄**（见 `notes/vendor-emac-regtrace.md`），**仍然死** ✗
  ⟹ 差异在 **probe 阶段**（`MDev_EMAC_init` 的 `HW_Reg_init`+`MemInit`，含 probe 期
  `CTL=0x1c` 自检），不在使能序列 ✓
* **下一步**：把 trace 的采集窗口推到 probe 阶段（同一钩子，上限 2000，从 `MDev_EMAC_init` 起），
  或者把 macb 的 ring 换成厂方的 `MemInit` 布局（厂方 `RBQP=0x01700000`，我们 `0x0169xxxx`）

### 工作流（重要 ✓）

* 迭代用 `ws.sh init base003 <ws>` + `ws.sh build/image`；`base003` 归档只读 ✓
* 每轮上机 `ws.sh verify` ≈ 5 min；挂死则 `powercycle` → Android → （需要时 `bb-read.sh`）✓
* adb 很不稳：**每次先 `adb kill-server && start-server && connect && sleep 2`** 再 push ✓
