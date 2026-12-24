# m7642 文档索引

> ## 当前入口（2026-12-24）
>
> 1. [`CURRENT.md`](CURRENT.md) — 当前交接总览（先读）
> 2. [`RULES.md`](RULES.md) — 动手前必读的规则、判读和写盘纪律
> 3. [`baseline.md`](baseline.md) — 当前基线 `base006-ns` / `base006`
> 4. [`BASELINE-STANDARD.md`](BASELINE-STANDARD.md) — 基线规范
> 5. 根 [`patches/README.md`](../../../patches/README.md) — 当前有效补丁系列及各目录 `TECH.md`
> 6. [`notes/confirm/53-MSTAR-DISPLAY-PORT-COMPLETE-2026-12-24.md`](notes/confirm/53-MSTAR-DISPLAY-PORT-COMPLETE-2026-12-24.md) — 显示线收尾清单

## 当前状态摘要

- **显示线已完成**：
  - 基础 DRM/KMS：tag `display-base = b93211bd11b5`，镜像 `51d180d7...`
  - Debian/Wayland：Weston 14.0.2 + Flex Launcher 2.2 已实机显示
  - AOSP 对齐：tag `display-aosp-full = f72aad79146a`，镜像 `8a2b1019...`
  - 补丁：根 `patches/03-display/`（基础 4 patch）+ `patches/08-display-aosp/`（可选 AOSP 层）
- **当前基线**：`base006-ns`（no-storage，initramfs SSH）和 `base006`（Debian rw）。
- **输入（遥控）和声音**：独立移植线，不在当前显示基础镜像里。
- **AOSP/HWC 用户态**：按用户要求暂停；当前只有内核级 AOSP 对齐 patch。

## 显示判读

显示结果用**相机帧 + `read_image` 看文字/图形**确认，不能用亮度、平均颜色或旧的 rung
颜色判断；黑屏在相机里常呈灰色。当前显示线已用相机验证 fbcon、Weston 和 Flex Launcher。

## 规则与事故

- 写盘规则、事故和判读纪律见 [`RULES.md`](RULES.md)；
  2026-12-11 整盘写事故见 [`INCIDENT-2026-12-11-emmc.md`](INCIDENT-2026-12-11-emmc.md)。
- 当前文档和历史文档冲突时，以 `CURRENT.md`、`RULES.md`、`baseline.md` 和根 `patches/` 为准。
- 本文件下面“专题文档”及更早的历史记录部分保留作查询；其中涉及旧 `base003`、
  `Documentation/.../patches`、已删除补丁目录的路径以当前根目录布局为准。

## 专题文档

| 文档 | 内容 |
|---|---|
| [hardware.md](hardware.md) | 这台机器上有什么硬件、主线认不认（14 项清单） |
| [upstreaming.md](upstreaming.md) | 每一块最后落到主线哪个目录（按子系统，不按设备） |
| [portability.md](portability.md) | 各驱动的离线编译移植成本评分（v7.3 + GCC 13.3） |
| [roadmap.md](roadmap.md) | 阶段划分与估工 |
| [display.md](display.md) | 面板怎么亮：GOP 寄存器探测 + simplefb 路线 |
| [uart.md](uart.md) | 串口：基址、8 字节寄存器步距、中断号（零驱动工作） |
| [gop-registers.md](gop-registers.md) | GOP 全量寄存器图、黄金基线、易变寄存器 |
| [usb.md](usb.md) | USB 寄存器地图（四路基址、16 位拼接访问器） |
| [USB-UPSTREAM.md](USB-UPSTREAM.md) | **USB 栈上游化结果**：5 个提交、实测事实表、验收判据、A/B 结果、还剩什么 |
| [USB-WIFI-HANDOFF.md](USB-WIFI-HANDOFF.md) | **USB WiFi（MT7663）全过程**：枚举根因、中断根因、模块化观测、挂点定位到 bulk 流量（§8 按轮次） |
| [UPSTREAM-PLAN.md](UPSTREAM-PLAN.md) | 上游化计划（已执行完毕，保留"当初怎么想"的记录） |
| [usb-phy.md](usb-phy.md) | UTMI 上电序列：活体 vs m7322 源码对照 |
| [hdmi.md](hdmi.md) | HDMI RX/TX 盘点（两条链路都零源码） |
| [smp.md](smp.md) | 多核启动协议（非标准 spin-table；§八：两条已知协议都不灵） |
| [CHANNEL.md](CHANNEL.md) | ★ 观测通道：复位/跨复位存活页/WDT 自动恢复（2026-11-27） |
| [vendor-wdt-xiu.md](vendor-wdt-xiu.md) | ★ 厂方 WDT / XIU 超时的寄存器图（反汇编所得） |
| [remote-testing.md](remote-testing.md) | 不插 U 盘、不按键的远程验证路径 |
| [ir-and-recovery.md](ir-and-recovery.md) | 红外救不了砖（解码在内核里）、mboot 的启动模式与远程恢复边界 |
| [mboot-bootmode.md](mboot-bootmode.md) | mboot 镜像结构、内置 env、`update_mode` 命令，以及为什么没有纯软件救砖路径 |
| [emmc.md](emmc.md) | eMMC 移植：FCIE 寄存器全表、`while(1)` 版本门槛；**末节：P4 写已完成并介质验证、文件系统层为什么挂** |
| [ramoops.md](ramoops.md) | 跨崩溃日志通道：地址落在内存洞反而不用改 DTB、`CON_PRINTBUFFER` 回灌、覆盖范围与盲区 |
| [recovery-stick.md](recovery-stick.md) | 自建 U 盘升级 BIN：格式实测、`mmc write.p`、救援盘与测试盘的脚本路线 |
| [flash-and-recovery.md](flash-and-recovery.md) | 怎么刷、怎么退：官方 32 字节容器版式、五张盘的分工、框架缓冲信标 |
| [pm51-standby.md](pm51-standby.md) | 待机是 PM51 硬件状态机：关机=交权给 MCU、红外电源键由 MCU 解码 |
| [online-test-ladder.md](online-test-ladder.md) | 在线验证的阶梯：从空模块到真探针 |
| [rung419-runbook.md](rung419-runbook.md) | **4.19 上机操作卡**：三级颜色判读、刷入、回滚、救砖 |
| [wdt-beacon.md](wdt-beacon.md) | ⚠️ **WDT 自动复位已否证（2026-11-21 实测，见 §34.13）**；本文保留作为 pstore/pmsg 通道与 boot 槽读数通道的记录 |
| [factory49-entry.md](factory49-entry.md) | 原厂 4.9 入口 `+0xFA0000` 判读卡、段界表、厂值 cmdline |
| [misc-bcb-readout.md](misc-bcb-readout.md) | BCB 布局与实测（`boot-recovery` 非消费式） |
| [emmc.md](emmc.md) | eMMC：分区表结构（无 MBR/GPT，MStar 表在 LBA1）、**P4 写已完成并介质验证**、文件系统层为什么挂 |
| [static/F-run-2026-11-27.md](static/F-run-2026-11-27.md) | 11-27 全天逐发实测记录（env/命令/读数），"数据自相矛盾"时的第一手资料 |
| [static/I-emmc-4.9-vs-7.3.md](static/I-emmc-4.9-vs-7.3.md) | 4.9 与 7.3 的 mmc 块设备注册对照 + "注册其实是好的"实测结论 |
| [static/J-next-feature.md](static/J-next-feature.md) | 下一步选型（**emac 已排除**：板上无可用网口）|
| `static/A…H` | 11-27 晚的专项分析：容器审计 / 阶梯设计 / 恢复路径 / 实现规格 / mboot 反汇编 / 基线回退清单 |

> **早期原始记录不在仓库里**：`boot-test.md`（5600 行的启动路径研究日志）、
> `ladder6`–`ladder9-readout.md`（已作废的颜色判据读out）已移出，见
> 仓库外的 attic 清单。它们的结论都已并入 `confirmed-facts.md`、
> `factory49-entry.md`、`display.md`。

| [prior-art.md](prior-art.md) | **同类案例与官方契约**：无串口时别人用什么信标（含我们已否证的两条）、ARM 板接屏的接口族、`simple-framebuffer` / `simpledrm` 绑定硬条款 |

## 可背下来的几条

1. **刷机限制在脚本区 CRC**：`.bin` 尾部 24 字节 = `16×0xFF + "12345678" + crc32(前 0x4000)`；
   分区镜像本身无签名（`verifiedbootstate=orange`）。工具 `fw/fix_footer_crc.py`。
2. **显示不用重做时序**：cmdline 有 `recovery_fbaddr=0x2D100000`，面板与 tcon 都是 bootloader 做完了；
   `grep -i tcon /proc/kallsyms` 零命中就是证据。
3. **USB 块是 16 位寄存器**，32 位 EHCI 寄存器由两个半字拼成（低半字 `2*off`、高半字 `2*off+4`）。
   主线 `ehci-platform` 不能直接替换，要补访问器。MT7663 那一路 = `pm+0x2600`。
4. **SMP 不是标准 spin-table**：release 寄存器在 `pm + 2*cpu-release-addr`，是 3 字邮箱 + ack。
   P0 单核即可。
5. **HDMI 零源码**：GPL 包里 `drv/hdmitx4vx1/` 只剩一个 Kconfig；HDCP 是硬件引擎 + OTP 密钥。
6. **串口不用写驱动**：`0x1F201300`，寄存器步距 8 字节（`reg-shift = <3>`），SPI 0，123 MHz。
   厂商把 8250 偏移翻倍再 `<<2`，净值就是标准 8250 —— 见 `uart.md`。
7. **eMMC 不用重写驱动**：`mstar_mci_v5.c` 本来就是 `mmc_host` 框架驱动，只实现 5 个回调。
   中断/时钟/异步 IO 三个私有依赖**在源码里都有「关掉」的编译开关**，关掉就退化成纯寄存器轮询。
   已搬进 7.3 并全内核链接通过，**改动约 94 行** —— 见 `emmc.md`。
8. **ramoops 能抓到早期日志，但抓不到"没进内核"**：`0x42300000` 落在内存洞里，
   没有 `struct page`，于是自动走 `request_mem_region()` + `ioremap_wc()` ——
   **不用改 memory 节点、不用 reserved-memory**。`CON_PRINTBUFFER` 会在
   `postcore_initcall` 时把 128 KB `log_buf` 整体回灌，所以 `setup_arch` 阶段的
   日志也能捞回来。盲区只有"连第 2 级 initcall 都没跑到" —— 见 `ramoops.md`。
9. **文字通道的唯一官方路径是 `simple-framebuffer`**：7.3 用 `CONFIG_DRM_SIMPLEDRM`（已从
   `drm/tiny/` 搬到 `drm/sysfb/`），4.19 用 `CONFIG_FB_SIMPLE`，两者**互斥**、DT 写法**相同**。
   节点必须在 `/chosen` 下（2026-11-20 已从根节点移过去）；`stdout-path` **保持指向串口**
   （`earlycon` 靠它推断），fbcon 靠 bootargs 的 `console=tty0`。
   4.19 当前 `FB_SIMPLE` 未开，**且开了也没用**——4.19 只吃外部厂值 DTB，里面没有该节点。
   见 `prior-art.md` §三、§5.1。

10. **有可用的探针读数通道了**（2026-11-21）：boot 槽 `code1` 探针写普通 DDR
    （`0x23080000`–`0x230F0000` 八页，每条 64 B）然后返回 `0xFA0000`，Android 起来后
    `probeRW op=r` 直读。不依赖屏幕 / pstore / DDR 跨复位。见 `confirmed-facts.md` §I、
    `wdt-beacon.md` §四。切 `0x419c0000`（ramoops）会挂——那块从没被写成过。

## 在线实验纪律

全部搬到 [discipline.md](discipline.md)，那里按「判读 / 赌注 / 观测 / 构建 / 本机环境」分类并写了代价。
**这里只留最危险的三条**（这三条各自单独造成过一次电视重启或一次救砖）：

1. **禁止 MMIO 盲扫。** 厂商块里有未实现空洞，读到就 external abort，arm64 直接 panic。
2. **「挂了就 `adb reboot`」是错的。** boot / recovery 都是单向车道，挂了就没 adb，只能 U 盘救砖。
3. **`boottest.sh arm` 只许执行一次。** 它会把自己写的镜像当厂值备份，第二次就永久失去回滚能力。

## 2026-12-01 追加

* [refs/vendor-wtbl-2g.txt](refs/vendor-wtbl-2g.txt) — **厂方驱动在 2.4 GHz 工作状态下的 WTBL 参考值**
  （用 `iwpriv wlan0 driver "get_wtbl N"` 采自 Android；对照我们自己的表项用）
* [RULES.md](RULES.md) **§10** — WiFi（MT7663）专项：判据、迭代手法、已排雷、当前卡点
* [CURRENT.md](CURRENT.md) §10 — 现状、下一步与待办的雷

## 2026-12-04 起的文档结构

**顶层只有六个文件，其余全在 `notes/`。**

| 文件 | 作用 |
|---|---|
| [`RULES.md`](RULES.md) | 动手前必读（唯一规则文件） |
| [`WORKFLOW.md`](WORKFLOW.md) | 工作区与工作流规范、`ws.sh` 命令与硬约束 |
| [`BASELINE-STANDARD.md`](BASELINE-STANDARD.md) | 基线标准：配方、G0–G6 闸门、16 条禁止事项 |
| [`baseline.md`](baseline.md) | 当前基线 `base006-ns` / `base006`（`base003` 为历史）|
| [`index.md`](index.md) | 本文件 |

## 历史记录：`notes/`

47 个过程中产生的文档 + `notes/static/`，**大部分已过时** ✓。
入口是 [`notes/README.md`](notes/README.md) —— 里面有"已知过时结论"清单 ✓，例如：

- "2.4G 已打通" 只在一次成功过（AP 拒绝电视 MAC，需 `mac_addr=1`）
- "`rw` 挂载会挂死" **错**（真因是缺 `CONFIG_QUOTA`）
- "`MACB=m` 起不来" **错**（真因是 initramfs 被污染）

**与顶层冲突时，以顶层为准。**
