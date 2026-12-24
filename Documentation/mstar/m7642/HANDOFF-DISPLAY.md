# 交接：显示适配（2026-12-05，给新会话）

> ## ℹ️ 显示线已完成（2026-12-24 更新）
>
> 显示线已从 12-07 的 blocked 状态完成：基础 DRM/KMS + Debian/Wayland/Weston + Flex Launcher
> 已实机验证，AOSP 对齐作为独立 patch 保存。当前状态见 [`CURRENT.md`](CURRENT.md)、
> [`notes/confirm/53-MSTAR-DISPLAY-PORT-COMPLETE-2026-12-24.md`](notes/confirm/53-MSTAR-DISPLAY-PORT-COMPLETE-2026-12-24.md)
> 和根 `patches/display-series/`。本文是 2026-12-05 的历史分析，部分结论已被后续工作细化。

---

> ⚠️ **已被 [`CURRENT.md`](CURRENT.md) 取代（2026-12-06）**。本文保留作历史；
> 其中"内核零驱动、TCON 全由 mboot 做完""颜色判据"等结论**部分已被推翻或细化**，
> 以 `CURRENT.md` 与 [`notes/display-write-path.md`](notes/display-write-path.md) §1–§90 为准。

> 前置：先读 [`HANDOFF.md`](HANDOFF.md) §12（现状）与 [`RULES.md`](RULES.md) §13（上机/观测规矩）。

## 0. 一句话

**macb 冻结**（emac 可用，见 §7）。下一步只剩**显示**：现在这台电视**要么黑屏没反应、要么雪花屏**，
而显示这条线的既往结论是"内核零驱动、TCON/面板时序全由 mboot 做完，内核只接管一块已在扫描的显存"。

## 1. 底盘（已经可用的，别重做）

| 项 | 值 |
|---|---|
| 基线 | **`base003`**（`baseline/base003/`）：Debian 13.8，`/` **rw**，PID 1 = **sysvinit**，eth0 `LOWER_UP`，在线 **> 4 min 不自复位** ✓ |
| 上机 | `tools/host/ws.sh init base003 <ws>` → `build` → `image` → `verify`（≈5 min/轮） |
| 观测 | ssh 进 Debian（`root@192.168.10.61`，key `~/coding/m7642-build/keys/id_m7642`）+ dmesg 直接读 ✓<br>挂死则 `tools/host/powercycle` → Android → `tools/host/bb-read.sh` ✓ |
| Debian 侧 | 标准件 apt 装；我们自己的只有 `boot-sysvinit/{m7642-net,init.m7642}` ✓ |

## 2. 已确认的显示事实（来自 `notes/07-display-gop.md`、`notes/display.md`）

| 项 | 事实 |
|---|---|
| 链路 | SoC 内置 **TCON 直出面板**（`tcon_type_extend=ST6451D02-5`），SoC 只"喂像素" |
| 内核驱动 | **没有**：`grep -i tcon /proc/kallsyms` 零命中 ⟹ 路线是 `simple-framebuffer`/`simpledrm` |
| 显存 | 地址**不在内核**，由 cmdline 交付：`recovery_fbaddr=0x2D100000`，1920×1080×32 = 8 MB |
| 像素格式 | 每像素 32 位字，**有效色只在低 16 位（RGB565）**；GOP 自报 `a8r8g8b8` |
| GOP 快照 | 运行态全量（3 idx × 16 bank × 256 off，1241 个非零）+ 黄金态 `artifacts/gop-1f240000.txt` |
| **颜色判读** | **两次作废，别再用**（`notes/07` §5）：按 ARGB 写会整体反向；洋红=缺绿是诊断信号 |
| **recovery 无显示** | 现场确认过：原厂 recovery 真在跑（`last_log` 有 `Data wipe complete`）但**屏幕全黑** ⟹ recovery 路径 GOP/背光没初始化 |

⚠ `base003` 里 `CONFIG_FB_SIMPLE=y`、`CONFIG_DRM=y`，但 **`CONFIG_DRM_SIMPLEDRM` 没开** ⟹ 现在走的是 fbdev 那条。

## 3. 症状（用户描述）

* **要么完全没有反应**（屏幕保持原样/黑）
* **要么雪花屏**（有信号但内容不是我们写的）

⟹ 这是**两种不同故障**，别混成一个问题：前者更像"通路没开"，后者更像"通路在扫但我们给的格式/地址不对"。

## 4. 上网查到的机制（本轮新查，2026-12-05）

1. **MStar 的显示术语与启动痕迹**（真实 MStar 电视启动日志）：
   `MDrv_PNL_Init`、`g_ptr_XCExtendRiuBaseAddr = 1F600000`、`GOP Boot Logo`、
   `TCON_2in1_ADDR`、`MIU0_DQS`、`===== set bootargs =====`
   —— 见 [emmc.wang 的 M7332 启动日志](https://emmc.wang/archiver/tid-4072.html?fid-5.html) ✓
   ⟹ 术语对得上：**panel init 与 GOP 是两个模块**，Riu 扩展基址 `0x1F600000` 值得和我们的窗口对照。
2. **mboot 自己就是显示通路的第一手初始化者**（MStar OAD/OSD 文档里的流程）：
   `panel_init` → `hdmi_init` → `get_addr_from_mmap("E_DFB_FRAMEBUFFER")` →
   `MsDrvGFX_Init` → `MsDrvGOP_Init` → `MsDrvGOP_Show`
   —— 见 [OAD 升级详解（含 OSD/mboot 流程）](https://raw.githubusercontent.com/seminar/televison_back/b49c1ddc73bce8752d73e8de6637460485f6436e/tv_src/OAD/USB&OAD%E5%8D%87%E7%BA%A7%E8%AF%A6%E8%A7%A3.pdf) ✓
   ⟹ **显存地址由 mboot 自己的 memory map（`E_DFB_FRAMEBUFFER`）决定**，logo 也是它画；
   这正好解释"cmdline 里的 `recovery_fbaddr` 是**另一条路径**的地址" ⚠️
3. **引导文件与屏参绑定**：升级包文档明确写 mboot.bin「关联到电视机的显示屏分辨率等相关参数」，
   每块主板升级前必须升对应引导文件 —— 见 [eserviceinfo 升级说明](https://www.eserviceinfo.com/pdfview.php?fileid=100211) ✓
   ⟹ 支持"**recovery 与 boot 是两套显示接口/两套初始化**"这个假说。
4. **社区先例**：`linux-chenxing` 生态里有 MStar SoC 跑主线 + "hacking to make framebuffer work" 的树
   —— [maniekx86/linux_msd781x](https://github.com/maniekx86/linux_msd781x) ✓（MSD7816/7818，6.7-rc 分支）
5. MT9652 是电视 SoC 家族，机芯/配屏对照表可用于确认本机配屏与同族机型的差异
   —— [MT9652 机芯机型对照表](https://www.guromao.com/chipset-ref/MT9652/page/2/) ✓

**综合假说（待验）**：
* **recovery 路径**：mboot 不初始化 GOP/背光 ⟹ 屏幕黑；
* **boot 路径**：mboot 用 `E_DFB_FRAMEBUFFER` 初始化 GOP 并画 logo ⟹ 有扫描输出；
* 我们自己的镜像**走的是 recovery→BCB 这条路** ⟹ 天生没有显示；而"雪花"可能是在**半初始化**状态下
  接管了扫描缓冲（格式/stride/地址不对），或者时序还在但像素格式不是 RGB565。

## 5. 第一轮实验建议（每条都要能落到 dmesg/寄存器，不靠颜色）

1. **先量"内核这边到底有没有接管"**（现在有 ssh，不必看屏幕）：
   `dmesg | grep -iE "simplefb|simpledrm|fb0|gop"`、`ls /sys/class/graphics/`、
   `cat /proc/fb`、`cat /sys/class/graphics/fb0/virtual_size`
2. **抓三种状态的 GOP 全量**（同一个脚本、同一批寄存器）：
   * Android 正常启动（adb 在位，**这是"已知可用"的参照** ⭐ 最值钱）
   * 我们的镜像进 Debian（现在）
   * 出现雪花时
   然后与 `artifacts/gop-1f240000.txt` 的黄金态做 diff（`tools/host/gop-diff.sh`）
3. **确认 `recovery_fbaddr` 与 GOP 实际扫描地址是否一致**：GOP bank0/1 里的 base/stride/geometry
   与 `0x2D100000`、1920×1080 对齐；不一致就说明"我们写的那块内存不是它在扫的那块" ⟹ 雪花/黑屏都能解释
4. **对照 `0x1F600000`**（MStar 日志里的 `XCExtendRiuBaseAddr`）与我们的 RIU 窗口，确认没有遗漏的显示窗口
5. **判据（怎么算成功）**：不是颜色，而是
   `simplefb/simpledrm probe ok` + `/sys/class/graphics/fb0` 存在 +
   GOP 寄存器与 Android 参照一致 + 人眼一次确认面板亮 ✓

## 6. 别踩的坑

* **颜色判读通道已作废两次**（`notes/07` §5）—— 不要再用"屏幕上涂个颜色"当判据
* **recovery 槽里没有显示** —— 在那里做的任何屏幕实验都不可读（`notes/display.md` §十）
* **`module_init` 从不执行**（`notes/display.md` §二）—— 那个"读寄存器"的年代留下的坑，探针要用 `rmmod` 触发 `exit`
* **`/tmp` 会被清**、**adb 极不稳**（先 `kill-server && start-server && connect && sleep 2`，RULES §13.6）
* `notes/07` §5 里那条"显存只认低 16 位"是**结论**：写 ARGB 会让判读整体反向

## 7. macb 冻结说明（不要在这条线上继续花时间）

macb 的 RX 一开 `RE` 就整机停；厂方的**使能尾部已逐条照抄**仍死 ⟹ 差异在 probe 阶段
（`MDev_EMAC_init` 的 `HW_Reg_init`+`MemInit`）。完整状态见 `notes/06-ethernet.md` 开头的现状块
与 `notes/vendor-emac-regtrace.md`。**emac（厂方驱动）可用**，所以网络不受影响 ✓

## 8. 仓库现状（接手前核对一次）

* `m7642`：`master` 已推远端；`patches/base003/` = **8 个桶 243 条，每桶都能独立 `git am` 到 `988117cc1`** ✓
* `linux-git`：`m7642-dev` 单分支（2026-12-05 由 `5g-attempts` 改名）、**243 条**、工作区干净；原 200 条历史在 tag `presplit-2026-12-05` ✓
* `base003` 的 `kernel/patches/` 是**拆分前**导出的 198 条（按时序仍可复现 base003）✓

---

## 9. 2026-12-05 16:2x–17:xx 的进展（本轮实测，接手先读这里）

> 详细数据在 [`notes/07-display-gop.md`](notes/07-display-gop.md) §8。

### 9.1 内核侧已经不是瓶颈了 ✓

`base003` 原样复跑（**一行没改**）：`simple-framebuffer chosen:framebuffer@2d100000`、
`format=a8r8g8b8, mode=1920x1080x32, linelength=7680`、`fb0: simplefb registered!`、
`Console: switching to colour frame buffer device 240x67`、`/proc/fb` = `0 simple`、
`vtcon1 bind=1`。**而且 fbcon 真的在往那块内存里画**（读 `0x2d100000` 前 512 KB：
只有 `0xff000000` 95.8% + `0xffaaaaaa` 4.2%，就是 VGA 浅灰字）。

### 9.2 ★ 但是：`0x2d100000` 根本不是面板在扫的那块 ✗

**实验**：先 `echo 0 > /sys/class/vtconsole/vtcon1/bind` 让 fbcon 停手，
再把 8 MB 全填 `0xff`（回读确认全 `ff`）—— **屏幕上一点变化都没有**，
还是那张"上半 logo、下半雪花"的旧图。

⟹ 两个结论：
1. **simplefb 再正确也点不亮屏幕** —— 这块地址不是面板的扫描源；
2. 屏幕上那张图是**上一次被驱动时留下的静态画面**（跨多次冷启动不变），不是本次启动画的。

### 9.3 GOP 侧：配好了，但没在跑

`0x1f240000` 起 4 KB 与 Android 黄金态只差 **90/2048** 个 16 位寄存器，几何全同；
相隔 2 s 采两份 64 KB 只有 **3** 个 word 变化，**没有帧计数器在走** ⟹ 显示通路当时是静止的。

### 9.4 ★★ mboot 自己的 env 里有完整内存地图（新证据）

`tools/host/boot-file.sh --env` → `~/coding/m7642-build/logs/boot-file/primary.bin`：

| 项 | 值 |
|---|---|
| `MI_GOP_GWIN_RB_ADR` | `0x2D100000`（16 MB）— GOP 的 GWIN ring buffer |
| `MI_AN_RECOVERY_BUF_ADR` | `0x2D100000`（32 MB）— `recovery_fbaddr` 指的就是它 |
| **`MI_BOOTLOGO_BUF_ADR`** | **`0x24E00000`（16 MB）— 开机 logo 缓冲** |
| `BootlogoFile` / `bootlogo_gopidx` | `/tclconfig/ffalcon/boot0.jpg` / `2` |
| **`bootcmd`** | `mmc read.p 0x23000000 dtb 0x100000; mmc read.p 0x25000000 boot 0x2000000; bootm 0x25000000` |
| **`recoverycmd`** | `mmc erase.p misc; mmc rescan; ext4load mmc 0:26 0x45000000 /local/root/boot/our.img; run stagecmd; bootm 0x45000000` |

**关键**：`boot-file.sh` 走的是 `recoverycmd` ⟹ **mboot 正常启动路径里的显示初始化
（logo 解码 + GOP 显示）从来没被执行过**。这与"recovery 槽没显示"的老结论对得上。

`/vendor/tvconfig/config/dfbrc.ini` 还纠正了一条：GOP 的地址字段是 **MIU 相对偏移**
（`MIU0_CPU_OFFSET=0x20000000`），所以 `0x2d100000` 会以 `0x0d100000` 出现 ——
但两种编码在 64 KB GOP 窗口里**都是零命中**，这条线索彻底作废 ✓

### 9.5 本轮已做/正在做的实验（一次只改一个变量）

| 轮次 | 变量 | 判据 | 结果 |
|---|---|---|---|
| r1 | 无（`base003` 原样） | 只测数据 | ✓ 见 9.1–9.3 |
| r2 | **DTS：`simple-framebuffer` 指向 `0x24E00000`**（`bootlogo`, `no-map`, 16 MB） | 屏幕变不变（二值） | ✗ 屏幕没变（9.5b）|

### 9.5b r2 结果：**也不对** ✗（2026-12-05 17:0x）

`simple-framebuffer` 指向 `0x24E00000` 后（live DT 已确认
`/proc/device-tree/chosen/framebuffer@24e00000`，回读该地址确实是 fbcon 的
`0xff000000`+`0xffaaaaaa`），屏幕**和前一次一模一样，还是半 logo**。

⟹ 面板既不在扫 `0x2d100000`，也不在扫 `0x24E00000`。
**那块 DTS 改动已 revert**（`8cbd7d3bc`），内核树重新与 `base003` 归档逐字节一致 ✓

### 9.5c ★★★ 于是结论反过来了：问题不在"扫哪块"，而在"没人初始化面板"

把今天的观测和 11-18 号那些"涂色能上屏"的记录放在一起，只有一种解释同时成立：

| 观测 | 解释 |
|---|---|
| 冷启动 Android：屏幕正常，有 logo + 动画 ✓ | **厂方 4.9 内核自己初始化 TCON/面板/背光** |
| 冷启动我们的内核：屏幕一帧不变（两次换地址都一样）✗ | 没人初始化 ⟹ 面板停在上次的静态帧 |
| 11-18 涂 `0x2d100000` 能看见纯蓝 ✓ | 那几次是**从运行中的 Android 热重启**进去的，GOP/TCON 还是 Android 配好的 |
| recovery 槽里屏幕全黑（老结论 §5.4）✓ | 同一个原因 |
| `bootargs` 里厂商写 `delaylogo=true` | logo 是**内核**画的（`mdrv_graphic_io.c`），不是 mboot |

⟹ **mboot 不负责面板初始化**；`MDrv_PNL_Init` 那些是**内核**（Android 4.9）的日志，
不是 mboot 的（`HANDOFF-DISPLAY.md` §4 当时把它们当成 mboot 的，这一条要更正）。
⟹ **simplefb 这条路线到 r2 为止已经证伪**：它只在"面板已经被别人点亮"的前提下有意义。

**所以显示这条线真正的工作量 = 一份最小的面板/TCON/背光初始化**，可选来源：

1. **TCL 的 GPL 源码**（`github.com/TCLOpenSource`，`mt9653` = M7332，同 MStar 血统，
   见 [`notes/tcl-gpl-sources.md`](notes/tcl-gpl-sources.md)）里的 `mdrv_pnl` / `mdrv_tcon` / `mdrv_gop`
   —— 拿到真正的写序列，比猜寄存器强得多；
2. 我们自己的 `mboot` dump（`~/coding/m7642-attic/artifacts/probe-out/mboot-part-full-2026-11-17.bin`，
   5 MB，里面有 GOP/PANEL 的字符串和代码）—— 但要确认它**到底有没有**这一段；
3. 反向对照：**热重启**（Android 运行中 → 我们的镜像）能把面板"继承"过来，
   这是唯一已知能让我们的像素上屏的办法，也算一条可用的实验通道（不是产品方案）。

### 9.6 ★ 关键观测（2026-12-05 17:1x，用户口述）——**mboot 会点亮面板**

> 冷启动 Android：**上电 2 秒出 logo，logo 停 5 秒，然后出开机动画。**

Android 的开机动画在内核 + `init` 起来之后（一般 ≥8 s），所以那个 2 秒的 logo
**只能是 mboot（或 ATF 早期）画的** ⟹ **mboot 具备点亮面板的能力，并且在这条路上真的执行了**。

⟹ 于是差别不在"mboot 会不会"，而在"**我们走的 `recoverycmd` 这条路会不会**"。
我们的路：`mmc erase.p misc; mmc rescan; ext4load …; run stagecmd; bootm`
—— **没有 logo/显示这一步，所以面板从来没被点亮** ✓ 全部观测都自洽了。

**⟹ 下一步就是换路：让我们的镜像走 mboot 的 `bootcmd`（boot 槽）。**

* 入口已经探明：`tools/host/mk-entry.py`（factory hook 证明入口在 `+0xFA0000`，且要 `x0=0x23000000`）
* 原厂 boot 分区备份：`~/coding/m7642-build/backups/partitions/boot-stock-backup.bin` ✓
* 坏了怎么救：`RESCUE-CARD.txt`，U 盘强刷，约 1 分钟，**已验证** ✓
* **成功之后就多一个可测的东西**：面板在亮、GOP 在跑 ⟹ 这时候采 GOP/显存
  才有意义（今天所有 GOP 数据都是"没在跑"的状态），也才能用 `gop-diff.sh` 和
  Android 黄金态真正对比，把 simplefb 的地址定下来。
* **B**：把 TCL GPL 的 `mt9653`（M7332）显示驱动扒下来，找 `MDrv_PNL_Init` 真正写的那组寄存器
* **C**：`recoverycmd` 里 `run bootcmd` 之类只是"跳过我们的镜像"，
  mboot 的命令表里**没有任何显示命令**（`bootm/bootd/ext4load/setenv/itest/mmc/i2c/mw/sleep/...`，
  已逐条列过），所以 env 那条路**已排除** ✗
* **D**：热重启通道（Android 运行中 → 我们的镜像）用来做实验，只为能看见像素，不作为方案

### 9.7 新工具与新坑（本轮）

| 工具 | 说明 |
|---|---|
| `tools/host/mmio-dump.c` | `/dev/mem` 读物理内存，**只读**；先 `pread()`，`EFAULT` 才回落 `mmap()` |
| `tools/host/mmio-read.sh <addr> <len> <label>` | 编译→scp→读→存 `artifacts/mmio/<label>.txt`（probeRW 同格式） |

⚠ **三条实测坑**：
1. `pread(/dev/mem)` 对 MMIO 与 `no-map` 保留区一律 `EFAULT`（arm64 走 `__va` 线性映射）
   ⟹ 那两种地址必须用 `mmap()`；
2. `mmap()` 拿到的是 uncached 映射，**逐字节 printf 式读 8 MB 会把整机拖到 sshd 不响应**
   （本轮发生两次；而且 `ssh` 客户端被杀后**远端的 dump 进程还在跑**，要 `pkill -f mmio-dump`）；
   ⟹ 先 `memcpy` 整段再 dump，窗口别超过几 MB；
3. **盲读大范围 MMIO 真的会挂机**：`0x1f000000` 起 8 MB 的 dump 在 `0x1f01a2e0` 处把板子读死
   （只能 `powercycle`）⟹ §五那条"读错地址不挂总线"**只对已知窗口成立**

---

## 10. 2026-12-05 17:2x–17:4x：**改走 boot 槽成功**（新的实验通道）+ 面板确实被重画了

### 10.1 现在我们的内核可以从 boot 槽启动 ✓（新能力）

`boot-file.sh` 那条 `recoverycmd` 路以外，第一次有了 boot 槽路：

| 项 | 值 |
|---|---|
| boot 分区 | **`/dev/mmcblk0p8`**（整分区 md5 = 原厂备份 `6272b10dcaf5e9efa40491d87f2c1289`，据此认出来的）|
| 原厂镜像形状 | `ANDROID!` 头，`page_size 0x800`、`header_version 1`、`kernel_addr 0x20280000`、**`ramdisk_size 0`**、`cmdline "buildvariant=user"` |
| 造镜像 | `tools/host/mk-bootslot.py <ws>` —— 只改 `kernel_size`，其余头字段逐字节照抄原厂；`+0xFA0000 = mov x0,#0x23000000; b primary_entry`（入口来历见 `tools/host/mk-entry.py`）|
| 写入 | **在 Debian 里直接写**：`scp` 到 `/tmp` → `dd of=/dev/mmcblk0p8 bs=1M conv=fsync`（16 MB，实测 **170 kB/s ≈ 96 s**，慢但可用）|
| 还原 | `dd if=backups/partitions/boot-stock-backup.bin of=/dev/mmcblk0p8`（Android 侧还有 `restore-boot.sh`）|
| 验证 | `/proc/cmdline` 是我们的（`console=tty0 … m7642_*`）、`/proc/fb` = `0 simple`、Debian 13.8 起、ssh 可用 ✓ |

⚠ 两个小坑：`/tmp` 每次启动被清 ⟹ 工具要重推；写 `/dev/mmcblk0p8` 时**不要**同时跑别的 eMMC 大 I/O。

### 10.2 ★ mboot 的 boot 路**确实**重画面板（用户现场确认）

* **boot 路**（`bootcmd`）：屏幕上是**完整的 logo** ✓
* **recovery 路**（`recoverycmd`）：那张"**上半 logo、下半雪花**"的旧帧 ✗

⟹ 面板在 boot 路上是活的、被 mboot 重新画过的；recovery 路上 mboot 不画，面板停在旧帧
（旧帧是更早某次实验留下的残影）。这条把 §9.5c 的推论又推翻了一半：
**不是"没人点亮面板"，而是"只有 bootcmd 这条路点亮"** ✓

### 10.3 ✗ 但现在还找不到它扫的是哪块显存

面板亮着，做了两个二值实验，**屏幕都不动**：

| 写入 | 方式 | 结果 |
|---|---|---|
| `0x2d100000` 起 8 MB 全 `0xff` | `tools/host/mem-fill`（只许写这两块保留区）| 屏幕不变 ✗ |
| `simple-framebuffer` 指到 `0x24e00000`（fbcon 画字）| DTS + boot 槽 | 屏幕不变 ✗ |

配套的测量（都在"面板亮着"的状态下）：

* GOP 窗口 `0x1f240000` 起 64 KB：**没有任何 RAM 形态的地址值**（0 个候选），和 recovery 路一样
* 但两条路的 GOP 窗口有 **18 个 word 不同**，最显眼的是 `+0x4c0` 的窗口几何：
  recovery 路 `960/1080`，boot 路 `360/576`（还有 `+0x4c8=100`）
* mboot env 里其余候选缓冲（`MI_JPD_OUT 0x32E90000`、`MI_VDEC_AEON 0x24170000`、
  `MI_VE_FRAME_BUF 0x24A39000`、`0x35400000`、`0x33E90000`）**采样全是 0** ✗
* 全 bank0 扫描（新加的 `mmio-dump --scan`，每 1 MB 取 1 KB 看"去重值数"）只找到：
  我们自己 boot 镜像的代码/initramfs（`0x25100000–0x25c00000`）、内核 Image 里的压缩 initramfs
  （`0x20c00000–0x20f00000`）、以及 `0x27500000`/`0x28e00000` 的 ARM32 代码残留
  —— **没有一块像"8 MB 图像"** ✗

### 10.4 ⟹ 下一步（静态，不占板子）

1. **反 mboot.bin**：从 5 MB dump 里找
   (a) 读 `BootlogoFile`（`/tclconfig/ffalcon/boot0.jpg`）之后解码到哪里、
   (b) 写 GOP 窗口地址/dst 的那几行（`GOP_CreateBufferByAddr` / `GOP_GWIN_*` / `GOPDst` 都在串里）。
2. 对照 **M7332（`mt9653`）GPL 源码**里的 `mdrv_gop` / `mdrv_pnl`，确认 M7642 的窗口 dst 字段编码。
3. 一旦知道地址 ⟹ 把 `simple-framebuffer` 指过去（本轮的工具链已经能 5 分钟一轮：
   `ws.sh build disp1` → `mk-bootslot.py disp1` → `dd` → `powercycle`）。
4. 备选：直接实现"MVP 版 GOP show"（enable + 窗口 dst = `0x2d100000`），
   等于把 mboot 那一步在核心里重做一遍 —— 就是最初的"要写驱动"那条路。

---

## 11. 2026-12-05 17:4x–18:0x：用"找像素"定位 logo 缓冲 —— 结论：**面板是静止帧，不是实时扫描**

### 11.1 方法（可复用）

不去猜地址，而是**拿图像本身当探针**：

1. 从 Android 取原厂 logo：`/tclconfig/ffalcon/boot0.jpg`（1920×1080，**72,713 字节**，
   在 `tvconfig` 分区 = `/dev/mmcblk0p5`）✓
2. 本地解码，挑一条**在整幅图里只出现一次**的 64 像素片段，按 4 种可能编码生成签名：
   `xrgb` / `argb` / `rgb565` / `bgr565`，外加**Y 平面（BT.601）**和**JPEG 原文**片段
3. 用新工具 `tools/host/mem-search.c` 在 RAM 里搜这些签名（**只读、只许 RAM**，
   地址低于 `0x20200000` 直接拒绝）

### 11.2 结果

* 第一次全 bank0 搜索（`0x20200000–0x41800000`，512 MB）：
  **Y 平面签名命中 `0x28714094`** ✓ —— 即 `boot0.jpg` 第 632 行、第 1008 列起的 64 个亮度值
* **几分钟后同一个签名在整个 bank0 里再也找不到** ✗

### 11.3 ⟹ 这个"找不到"才是本轮最重要的一条

如果显示引擎在**持续扫描**那块内存，内核把 logo 覆盖掉以后屏幕**必然花掉**。
但屏幕一直显示完好的 logo，而这几个字节已经被内核回收重用
⟹ **显示通路没有在持续扫描**：mboot 把 logo 画进普通 RAM（不是 env 里那几块保留区），
之后面板/TCON **保持最后一帧**，不再从内存取像素。

⟹ 这解释了这一轮**所有**"填色不上屏"的实验（两块候选缓冲都试过），
也解释了 recovery 路为什么是"半 logo + 雪花"的旧帧 —— 那是更早某次留下的静态画面。

⟹ **所以 simplefb 这条路到此确认走不通**：它不是"地址不对"，而是"**没人让显示引擎跑起来**"。
真正的活儿是**一份最小的显示初始化**（面板/TCON 时序 + GOP 平面使能与连续扫描），
`HANDOFF-DISPLAY.md` §9.5c 列的三个来源仍然有效。

### 11.4 附带结论（都是这轮实测的）

| 项 | 结论 |
|---|---|
| boot 槽写入 | **只能从 Debian 写**：Android 的 `/factory/su -p` 拿到 uid 0 但**没有 `CAP_DAC_OVERRIDE`**，`/dev/block/mmcblk0p8` 是 `system:drmrpc 0660` ⟹ `dd` 一律 `Permission denied` ✗ |
| eMMC 写速 | ~**150–170 kB/s**（16 MB ≈ 96 s，32 MB 还原 ≈ 221 s）⟹ 一个 boot 槽轮次 ≈ 4–6 min |
| 重 I/O 之后 | 板子会进入"ping 通、ssh 15 s 无 banner"的状态，**要 `powercycle` 才回来**（`notes/09-pitfalls.md` 再加一条）|
| logo 来源 | `boot0.jpg` 是 1920×1080 JPEG，mboot 解码后是 **YUV（Y 平面签名命中）**，不是 ARGB/RGB565 |

---

## 12. 2026-12-05 18:0x：转向"自己写显示初始化"（`notes/display-init.md`）

按上一轮的结论（面板是静态帧、没人持续扫描），这一轮开始挖驱动。要点：

* 拿到 **TCL mt9653（M7332）GPL 源码**的 GOP/面板驱动（`~/coding/m7642-build/ref/mt9653/`），
  关键函数：`_phy_to_miu_offset()` → `KDrv_HW_GOP_SetDram_Addr()` → `SetPitch()` → `GOP_SetGopGwinHVPixel()`，
  以及 `MApi_GOP_Init/InitByGOP/SetConfigEx/IsRegUpdated`、`_mtk_tgen_init()`、`mtk_render_output_en()`
* **mboot 反汇编**（ARM32、基址 `0x27400000`，`~/coding/m7642-attic/artifacts/mboot-2026-12-05.asm`）给出两条硬事实：
  1. mboot 只碰 **`0x1f200000`/`0x1f201000`/`0x1f204000`(25 处)/`0x1f206000`** 这几页
     —— **`0x1f240000` 不是它写的那个块**（我们之前一直读错了块，这解释了"搜不到地址"）；
  2. **64 位地址拆成四个 16 位半字**写到连续 RIU 字上（`+0x130/+0x140/+0x150/+0x160` 各一组）
* 现场 dump `0x1f204000`（419 个非零）已存档 `artifacts/mmio/gop-1f204000-1811.txt`；
  但那四组的当时值拼起来不是物理地址 ⟹ **还要在"面板正在显示 logo"的瞬间抓一次**才能定位真正的扫描地址槽

细节、目标形态和下一步动作清单都在 [`notes/display-init.md`](notes/display-init.md)。
