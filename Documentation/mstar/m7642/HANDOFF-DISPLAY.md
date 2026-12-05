# 交接：显示适配（2026-12-05，给新会话）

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
