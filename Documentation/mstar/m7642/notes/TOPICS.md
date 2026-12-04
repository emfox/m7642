# TOPICS — 九个主题文件在回答什么问题，以及原始文件的去向

## 一、九个文件各回答一个问题

| 文件 | 它回答的问题 |
|---|---|
| [01-emmc-storage.md](01-emmc-storage.md) | eMMC 驱动搬到 7.3 到什么程度？ext4 为什么曾经挂不上、后来怎么通的（`CONFIG_QUOTA`/`QFMT_V2`/`QUOTA_TREE`）？硬挂时用什么把现场带出来？ |
| [02-wifi-mt76.md](02-wifi-mt76.md) | MT7663 现在能不能用？为什么"时好时坏"（AP 拒绝电视自己的 MAC）？厂方 `wifi_mt7663.cfg` 里到底有什么？hand-over 桩为什么把 initramfs 写坏了？ |
| [03-usb-phy.md](03-usb-phy.md) | 哪几路 USB 控制器/端口是活的？PHY 窗口在哪？厂方的 UTMI 上电序列哪些能照抄、哪一段必须改？ |
| [04-boot-mboot.md](04-boot-mboot.md) | mboot 的 env 里哪些键要紧、精确值是什么？`bootcmd`/`recoverycmd`/`stagecmd` 怎么分工？`ANDROID!` 容器怎么排布、mboot 的 `bootm` 到底做什么？阶梯设计最后定成什么样？ |
| [05-recovery.md](05-recovery.md) | 砖了怎么救，按什么顺序升级代价？哪些事绝对不能做？BCB 的语义到底是什么？ |
| [06-ethernet.md](06-ethernet.md) | 有线口是哪颗 MAC、走哪条驱动？厂方驱动和 `macb` 各自到什么程度？为什么 `eth0` 是唯一不能弄丢的东西？ |
| [07-display-gop.md](07-display-gop.md) | 显示怎么在不写驱动的前提下亮起来？GOP 寄存器地图长什么样、怎么当"黄金状态"用？为什么颜色判读这条路被作废了两次？ |
| [08-hardware-misc.md](08-hardware-misc.md) | SoC 有哪些东西、主线支持到哪？SMP 为什么 DT 写 spin-table 实际走 PSCI？**串口怎么接**（唯一的早期通道）？看门狗/待机/ramoops/路径/厂方源码出处？ |
| [09-pitfalls.md](09-pitfalls.md) | **哪些坑会再咬我一次？** 每条三行：现象 / 根因 / 判据或修法，按概率排序。 |

---

## 二、原始文件的去向（可以照这张表删）

### 已完整吸收（结论都进了新文件，原文可以删）

| 原始文件 | 进到 |
|---|---|
| `emmc.md` | 01（另：mboot/BCB 机制那段进 04） |
| `static/L-ext4-path.md` | 01 |
| `static/O-instrument.md` | 01（介质黑匣子布局/格式/缺陷） |
| `static/F-run-2026-11-27.md` | 01（eMMC 写）+ 04（装载地址、dtb 偷 cmdline、入口矩阵） |
| `CHANNEL.md` | 01（四条通道、跨复位存活页）+ 05（三条复位路径） |
| `static/I-emmc-4.9-vs-7.3.md` | 01 ⚠ 见 §三.1 |
| `static/N-wifi-miu.md` | 02（WiFi 全流程、handover 冲突、厂方 MIU 冲刷）+ 06（§36–43 有线部分） |
| `USB-WIFI-HANDOFF.md` | 02（USB 层根因、bulk 硬挂史）+ 03（枚举成功的三件事） |
| `WLAN_LIB_COMPARE.md` | 02（19 条命令逐条比对、`0x31` vs `0x48`） |
| `usb.md` | 03 |
| `usb-phy.md` | 03 |
| `usb-port.md` | 03（16 轮日志压缩成"五个真错误"+ 判据链） |
| `USB-UPSTREAM.md` | 03（上游化 6 个提交、验收判据、A/B） |
| `mboot-env.md` | 04 |
| `mboot-bootmode.md` | 04（镜像结构、内置 env、三条证据链、无软件救砖路径） |
| `static/A-container-audit.md` | 04（容器字段、`code0` 语义、`STUB_AT` 错位、`M764` 字节序） |
| `static/G-mboot-bootm.md` | 04（`bootm` 行为全表） |
| `static/B-ladder-design.md` | 04（阶梯设计 + 被 `E` 修正的三处常量） |
| `static/D-conclusion.md` | 04（行动单、两处工具修正、上机计划） |
| `static/E-implementation.md` | 04（记录页、扳机、布狗序列、静态断言） |
| `static/C-recovery.md` | 05（env 考古、BCB 源码实证、死因清单、决策树） |
| `flash-and-recovery.md` | 05（BIN 32 字节版式、CRC 闸门、`rescue-fast.bin`、复发与自我强化） |
| `recovery-stick.md` | 05（救援盘两条脚本路线） |
| `ir-and-recovery.md` | 05 + 08（PM51 拥有电源键、红外边界、`/impdata`） |
| `factory49-entry.md` | 05（厂值入口 `+0xFA0000`、`code1` 对照）+ 04（`text_offset`/`image_size` 对照） |
| `entry-ladder.md` | 05（颜色阶梯、判读纪律、三条旧误判） |
| `rung419-runbook.md` | 05（4.19 对照实验、三种实际颜色、回滚） |
| `misc-bcb-readout.md` | 05（BCB 假读数、48 字节无害） |
| `static/H-baseline-rollback.md` | 05（env 归档 + 从零恢复顺序 + 两条断言） |
| `static/OLD-recovery-slot.md` | 05（旧"刷 recovery 槽 + BCB"流程，仅作历史） |
| `display.md` | 07 |
| `gop-registers.md` | 07（寄存器地图、易变寄存器、黄金状态工具） |
| `prior-art.md` | 07 ⚠ 见 §三.2（display 契约 + 信标矩阵 + 同类项目方法论） |
| `hardware.md` | 08（DT 是中断号表、设备清单、内存布局） |
| `smp.md` | 08（spin-table 的原始线索；其结论被 `M-smp-psci.md` 改写） |
| `static/M-smp-psci.md` | 08（**PSCI 才是真路径**，4 核实测） |
| `uart.md` | 08（基址、`reg-shift=3`、ttyS2 vs ttyS0） |
| `vendor-wdt-xiu.md` | 08（WDT 真寄存器图、XIU 超时无效） |
| `wdt-beacon.md` | 08（"WDT 不咬"的作废记录、ramoops 布局与记录头） |
| `pm51-standby.md` | 08（PM51、待机=切电、"回待机≠重启"） |
| `ramoops.md` | 08（内存洞、覆盖范围与盲区） |
| `paths.md` | 08（仓库/构建布局、DTS 三份副本、设备与红外通道） |
| `tcl-gpl-sources.md` | 08（TCLOpenSource 17 仓库、`TEXT_OFFSET`、PSCI 线索） |
| `PACKAGE-STUDY.md` | 08（付费包 16/103 对象、不能编译）+ 02（缺 `nic_rx.c`） |
| `UPSTREAM.md` | 06（**部分吸收**：macb 路线/改动/实测已提纯；其余是逐轮过程日志） |

### 部分吸收：它们本身是"活台账"，不建议删

这些文件不是过程日志，而是**要保持更新的索引/事实库**。我把它们里的结论抽进了新文件，
但它们仍然有独立价值（每天在改）：

| 文件 | 为什么留着 |
|---|---|
| `confirmed-facts.md` | **397 段时间线工作日志，最权威的原始记录**（17,830 行）。新文件里凡标"实测"的多数最终出处是它 |
| `BASELINES.md` | 镜像台账（md5 / git 提交 / 配置 md5 / 判据）。新文件只抽了结论，台账本身要持续维护 |
| `TODO-history.md` | 被取代的任务清单 + 一批"已知坑"的原始叙述 |
| `baseline-history.md` | 基线历史与被取代的判据 |
| `STATUS-2026-12-02.md` / `SUCCESS-2026-12-03.md` | 两个时间点的状态快照（后者含 2.4G 那次成功的数据） |
| `README.md` | `notes/` 的入口说明与"已知过时结论"表 |
| `discipline.md` | 已声明并入 `RULES.md`，只剩跳转 |

### 未能安置（没有对应的主题文件，我也没有吸收）

| 文件 | 内容 | 为什么没安置 |
|---|---|---|
| `hdmi.md` | HDMI 输出（内核里零源码） | 属于"显示"但**不是** `simple-framebuffer` 那条链路；内容不足以单独成节。若要保留，建议并入 07 的"不做"清单 |
| `upstreaming.md` | 各子系统该落到主线哪个目录 | 属于**上游化规划**，不是 bring-up 现状；九份 brief 里没有对应问题 |
| `UPSTREAM-PLAN.md` | USB 栈上游化的计划书 | 计划已完成，结果在 03；计划本身是过程物 |
| `roadmap.md` | 阶段划分与估工（P0–P4） | 估工已被现实推翻多处（eMMC "3–6 周"→实测 1–2 周），留着会误导 |
| `portability.md` | 离线移植成本评分 | 评分表，结论已散落在 01/03/06 |
| `online-test-ladder.md` | 从空模块到真探针的在线验证阶梯 | 方法论已被 `display.md`/`wdt-beacon.md` 的"模块壳"章节覆盖 |
| `remote-testing.md` | 不插 U 盘、不按键的远程验证路径 | 已被 `boot-file.sh` + 红外 + 插座三件取代（08 §5.5 / 05 §1） |
| `SHIM-PLAN.md` | WiFi shim 的待实现命令清单 | 进行中的 TODO，不是结论 |
| `WLAN_LIB_ARCH.md` | `wlan_lib.c` 的架构分层 | 与 `PACKAGE-STUDY.md` §二 重复；层次图已在 08 §10.2 |
| `static/J-next-feature.md` | "下一个功能选什么"的决策（emac → 黑匣子 → WiFi） | 决策已执行完毕；其"emac 作废"结论**后来又被推翻**（见 09 §89），单独留着危险 |

---

## 三、我对任务书做的两处偏离（都是因为原表把文件归错了主题）

### 3.1 `static/I-emmc-4.9-vs-7.3.md` → 放进 **01**，不是 06

任务书把它列在 `06-ethernet.md`（"如果它存在"）。**它存在，但内容 100% 是 eMMC**：
4.9 的 `alloc_disk`+`device_add_disk` 与 7.3 的 `blk_mq_alloc_disk`+`add_disk_fwnode()` 逐条对应，
以及 `mmc_blk_open()` 的 `-ENXIO` 与 kref 归零假设。放进 06（以太网）会毁掉那份 brief 的可信度，
所以放进了 01 §4。若你要求严格照表，把这个文件的内容移到 06 即可，但我建议保持现状。

### 3.2 `prior-art.md` → 放进 **07**，不是 06

任务书把它列在 `06-ethernet.md`。**它一个字节的以太网内容都没有**：讲的是
①无串口时用什么信标（含"PSCI 复位/看门狗信标已被否证"）、②电视整机的显示接口族与
`simple-framebuffer` 官方契约、③linux-chenxing / SDM845 的方法论。全部属于 07 的范围。

### 3.3 顺带说明：06 的真实来源

既然那两个文件都不讲以太网，`06-ethernet.md` 是从下面这些地方抽出来的：
`static/N-wifi-miu.md` §36–43（厂方 EMAC 打通全过程）、`UPSTREAM.md`（macb 路线，
含 2026-12-04 的 `dma_alloc_coherent` 硬挂与线性页修法）、`confirmed-facts.md`
的 `2026-12-04 05:3x–08:3x` 与 `2026-12-04 07:5x`（DT `compatible` 根因）。
`06` 里所有"必须保留"的要点（macb 硬挂/线性页/基址/两处 `dma_alloc_coherent`/
11-29 的 probe 与 `eth0` 注册/`macb_open` 挂死/`m7642_nonet=1`/DT 只有 `compatible`）
都在那一节里，且都有实测出处。

---

## 四、文件之间互相矛盾的地方（以及我信了谁）

| # | 矛盾 | 涉及文件 | 我采信 | 理由 |
|---|---|---|---|---|
| 1 | "连 tmpfs 都挂 ⟹ mount 路径有问题" vs 实际是差一错误 + 配置没有 tmpfs/ext4 | `emmc.md` 末节 / `static/L-ext4-path.md` | **L-ext4-path** | 它给出了 `p[16]` 的下标错误、归档镜像的 bootargs、`bbl2` 的 errno 22/19 |
| 2 | "`rw` 挂载会挂死，必须 `ro`+`noload`"（12-04 三次）vs `rw` 完全可用 | `confirmed-facts` 19:3x / 20:1x | **20:1x** | 19:3x 那几发跑的是**预编译的旧 `init`**（它挂的是 `ro`），根本没执行过 `rw`；20:1x 加了 `QUOTA`/`QFMT_V2`/`QUOTA_TREE` 后实测写入读回 OK |
| 3 | `CONFIG_MMC_BLOCK_MINORS=32` 是修法之一 vs 改了也无效 | `CHANNEL.md` §四 / `static/F-run` §十六补记 | **F-run** | F-run 有"改配置重建后 `mmcblk0p` 出现次数仍 = 0"的实测；真因是无 MBR/GPT + `/init` 太早 + `/dev` 空 |
| 4 | "这台机没有可用有线网口，emac 作废" vs 有线口是 100 Mbps 真口 | `static/J-next-feature.md` / `static/N-wifi-miu.md` §36.1 | **N-wifi-miu** | J 的结论是**没插网线**时下的；插上后 `carrier 1 / speed 100 / 真实流量` |
| 5 | DT 的 emac 节点 `compatible` 用哪个 | `UPSTREAM.md`（改成 `mstar,m7642-emac`）/ `confirmed-facts` 07:5x | **confirmed-facts（恢复成 `mstar-emac`）** | 改成 `mstar,m7642-emac` 后 vendor 驱动绑不上 ⟹ 从来就没有 `eth0`。macb 侧改为两个串都接受 |
| 6 | SMP 走 spin-table 邮箱 vs 走 PSCI | `smp.md` §三/§八 / `static/M-smp-psci.md` | **M-smp-psci** | 厂方 `cpu_read_ops()` 在 `tee_mode=optee` 下把 ops 覆盖成 PSCI；加 `psci` 节点后 4 核实测起来 |
| 7 | "热插拔前后邮箱不变 ⟹ 厂商不用邮箱" | `smp.md` §八 | **推翻** | `prepare_cpu` 只在 `smp_prepare_cpus()` 调一次，热插拔走另一条路 ⟹ 不变是必然 |
| 8 | WDT 复位保不保 DRAM | `wdt-beacon.md`（保）/ `vendor-wdt-xiu.md`（丢）/ `static/F-run` `ep4`（丢） | **丢** | `ep4` 复位后两页直接读回全零；`wdt-beacon` 那次"保"是**厂内核 panic + 5 s 狗**的另一种场景 |
| 9 | "WDT 不咬" vs WDT 真的能用 | `wdt-beacon.md` / `vendor-wdt-xiu.md` | **vendor-wdt-xiu** | 前者写的 `pm+0x600C` 不是超时寄存器；真图在 `utpa2k.ko` 的 `HAL_WDT_*`，实测 5 s/4 s 都咬 |
| 10 | `0x23090000` 会被 dtb 装载覆盖 | `static/A-container-audit.md` P2 / `rp6` 实测 | **实测（能用）** | P2 把"内容长度 23,283 B"当成了"传输长度"；env 写死 `0x00100000`，但两发实测 2/2 存活。**理由句已作废，结论保留** |
| 11 | 基线内核源码在不在分支里 | `static/F-run`/"穷举" vs `confirmed-facts` 13:0x/14:1x | **部分成立** | `exact1` 的 `init.c` 编不过；但 `m7642/initramfs/init.c` 是对的，且驱动/配置/工具链与基线一致（93.7% 字节相同） |
| 12 | `initramfs` 那份 943032 字节的 `init` 是不是 `init.c` 编的 | `confirmed-facts` 12:1x | **不是** | 源码晚 6 分钟，尺寸相同是巧合 —— 这条差点把"基线不可复现"变成定论 |
| 13 | USB 端口 3 的物理基址 | `usb.md` §2（`0xFD202600`）vs `USB-UPSTREAM.md`/`usb-port.md` §12（`0x1f022600`） | **`0x1f022600`** | `/proc/vmallocinfo` 实测 `phys=1f000000`；同一行里的 VA `0xffffff800a022600` 才是对的 ⟹ `usb.md` 那个物理地址是笔误（`1F`→`FD`） |
| 14 | USB 寄存器是"扁平 32 位"还是"分裂式" | `usb-port.md` 第 12 轮 / 第 13 轮 | **分裂式（`split-registers` 保留）** | 读全 8 个 dword 后，扁平布局会把 HCSPARAMS 读成 `0x100`（N_PORTS=0），自相矛盾 |
| 15 | `has_tt` / `m7642_has_tt` 开关有用 | `ehci-mstar.c` 早期结论 / `static/N-wifi-miu.md` §2 | **死代码** | 只定义了 static bool 与 `early_param`，从没有 `hcd->has_tt = ...`；`ehci.h:697-706` 无条件返回 high-speed |
| 16 | ramoops 的物理地址 | `ramoops.md`（厂 DTB `0x42300000`）/ `wdt-beacon.md` + `/proc/iomem`（`0x41900000` 四区） | **两处都写、并标 ⚠ 未确认** | 两份文档各说一套，我找不到把它们统一起来的实测；见 08 §7.2 |

---

## 五、给下一个人的三句话

1. **先读 [`09-pitfalls.md`](09-pitfalls.md)**，它有 118 条，前 20 条会让你少烧掉几天。
2. **判"镜像坏了"之前先 `grep "Kernel command line"` + 看黑匣子 boot 号有没有 +1**；
   判"驱动挂了"之前先确认它**被绑定了**；判"寄存器读不到"之前先复核地址算术。
3. **`eth0` 是唯一的管理通道**（WiFi 的 `ndo_open` 会超时），任何动 `MSTAR_EMAC` 或 DT
   `compatible` 的改动都等于自断后路。
