# M7642（TCL 65S535D Pro）Linux 移植 —— 交接文档

> 最后更新：2026-12-06 27:3x
> 仓库：`git@github.com:emfox/m7642.git`，分支 `master`，最后提交 `ac0e153`
> 本文件写给"下一个对话/下一个人"：读完它就能接着干，不需要重读 3000 行笔记。

---

## 一、一句话现状

**eMMC / 网络 / USB / 串口控制台都已工作并发布；显示是唯一未完成项** ——
已把厂方的寄存器地图、GPL 源码、以及厂方内核（带 43,832 符号）全部拿到并读通。

**2026-12-06 更新（重要）**：反汇编厂方内核后，旧结论"可见图层 = mux2 = GOP0"已被更正 ——
OSD 使能位是 `bit(15−opMux)`，mux→实例绑定在 `GOP_MUX(0x1F2405F8)`（本机 mux0→GOP2、mux1→GOP0、mux2→GOP1）；
而且厂方 fb 驱动那条 `probe/pan_display` 路径是 **recovery 专用**（受进程名门控），Android 走的是只翻地址的 GFLIP 路径。
现场只读快照显示**配置层面已经自洽**（三个 GOP 窗口都指向 `0x24E00000`、三路 mux 全开、2× 放大生效、
`fb0` = 设备树 simple-framebuffer 且 fbcon 正在画）——**先确认屏幕上到底是什么**，见 §十-0 与
`notes/display-vendor-seq.md`。

> **2026-12-07 补（显示线已暂停）**：通宵 38 轮后仍未能让面板显示我们自己的数据。
> **接手先读 [`notes/PAUSE-2026-12-07-display.md`](notes/PAUSE-2026-12-07-display.md)**（一页纸交接：
> 8 条确定事实、已排除清单、阻塞条件、三条解锁途径、板上已备好的分块实验）。
> 完整结论见 [`notes/DISPLAY-CONCLUSION-2026-12-07.md`](notes/DISPLAY-CONCLUSION-2026-12-07.md)。

> **2026-12-06 22:0x 补**：上面"先确认屏幕上到底是什么"**已经有答案**（`display-android-flow.md` §30：
> 零干预时 console 已改写 `0x24E00000`，面板仍是原 logo ⟹ GOP 取数没到屏）。别再回到这一步。
> 归档结论的两处前提当晚被推翻（"RPC 抽不出写序列"、"`0x1F205xxx` 地址不存在"），
> **继续之前先读 [`notes/DISPLAY-OPTIONS.md`](notes/DISPLAY-OPTIONS.md)**。

---

## 二、板子与访问

| 项 | 值 |
|---|---|
| 板子 | TCL 65S535D Pro，SoC **MStar M7642**（对外称 MT9652），ARM64，2.6 GB RAM，eMMC |
| 面板 | 3840×2160，V-by-One 8 lane 双口，自带 TCON（`ST6451D02-5`）|
| IP | `192.168.10.61` |
| Debian | `ssh root@192.168.10.61`，key `~/coding/m7642-build/keys/id_m7642`（无密码）|
| Android | `adb connect 192.168.10.61:5555`（厂方镜像，用于救援/取数据）|
| 电源 | 智能插座 + IR（`tools/host/powercycle`），**这是唯一的电源控制手段** |

### 启动的两条路（重要）

1. **boot 槽路**：`mboot` 的 `bootcmd` 从 **p8** 启动（Android 平时走这条）。
   我们用 `tools/host/flash-bootslot.sh` 把自建镜像写进 p8。
2. **recovery 路**：把 BCB 置成 `boot-recovery`，`mboot` 执行 `recoverycmd` 环境变量里的命令 ——
   我们的 `boot-file.sh` 把 recoverycmd 设为
   `ext4load mmc 0:26 0x45000000 /local/root/boot/our.img; run stagecmd; bootm`，
   即**从 Debian 根分区（p26）读一个文件来启动**，不碰任何分区，最安全 ✓

> 日常开发用 **recovery 路**（`tools/host/boot-file.sh <img>`）；
> 要测"Android 平时那条路"才刷 p8。

### 灾难恢复（板子起不来时）

**U 盘救援**（文档 §139.3，唯一有效手段，需物理操作）：

```bash
cp ~/coding/m7642-build/backups/fix/rescue-fast.bin /media/<U盘>/V8-T652T03-LF1V147.bin
md5sum /media/<U盘>/V8-T652T03-LF1V147.bin    # 必须 7e8ef7a725e163672af7fb824b066abc
```
关机状态下**按住机身电源键 → 插电 → 按住 10–15 s** 到出现进度条。
救完板子回 Android；再依次跑 `tools/host/set-env-rec.sh`、`tools/host/boot-file.sh --env`。

---

## 三、已经工作的部分（不要重做）

| 子系统 | 状态 | 笔记 |
|---|---|---|
| eMMC 高速模式 | ✅ 完成并发布（写 16 MiB 0.46 s ≈ 36.5 MB/s）| `notes/01-emmc-storage.md`、`patches/emmc-speed/` |
| 以太网 | ✅ 1000M 工作 | `notes/06-ethernet.md` |
| USB（xHCI/PHY）| ✅ 工作 | `notes/03-usb-phy.md` |
| 串口控制台 | ✅ `ttyS0` | `notes/04-boot-mboot.md` |
| 启动链 / recovery | ✅ 已摸清并工具化 | `notes/04-boot-mboot.md`、`notes/05-recovery.md` |
| **显示** | ⛔ **已暂停（12-07，38 轮后 blocked）** —— 先读 [`notes/PAUSE-2026-12-07-display.md`](notes/PAUSE-2026-12-07-display.md) | `notes/display-write-path.md`（§1–§93）+ `notes/display-android-flow.md`（§1–§69）+ `notes/display-vendor-seq.md` |

---

## 四、显示：已确认的事实（都可复现）

1. **【2026-12-06 更正】OSD 使能位 = `bit(15 − opMux)`**（反汇编 `MHal_GOP_SetOSDBEnable` 确认）：
   mux0=bit15、mux1=bit14、mux2=bit13、mux3=bit12、mux4=bit11。
   旧说法"bit12=mux0、bit11=mux1、bits15/14/13=mux2"**是错的** —— 那三位其实是 opMux0+1+2 **同时开**
   （错因：`orr #0xffff8000` 是 32 位立即数，紧跟 `uxth` 截断，净效果只有 bit15）。
   逐位实测仍然成立，但要重新解释：0x1000/0x0800 黑屏是因为那两路（opMux3/4）本来没内容。
2. **【2026-12-06 新】mux→实例绑定在 `GOP_MUX`（`0x1F2405F8`）**，3 个 3-bit 字段，字段 *i* = "mux *i* 属于哪个 gop"。
   本机实测 `0x42` ⟹ **mux0→GOP2、mux1→GOP0、mux2→GOP1**。
   这解释了"配 GOP0 画面会变"（它承载 mux1）和"配 GOP2 无效"（mux0 从未被单独打开过）。
   详见 `notes/display-vendor-seq.md` §3。
3. **窗口寄存器是影子/双缓冲**：配置后内容曾出现**一帧**（用户看到一秒的暗红 = 我们的红象限），
   随后被回滚。提交位按厂方试过（`GOP_BAK_SEL` bit9 + 实例位）**仍不能锁存**。
4. **格式必须是 ARGB8888（ctrl bits 7:4 = 5）+ CSC bit4 = 0**，否则绿底（ARGB 被当 YUV422）。
5. **VSYNC 是有的**（`GOP_INT` bit8 会置位）；"没有 vsync"是早期错误结论，已撤回。
6. **GOP 地址字段是 MIU0 相对偏移**，`0x24E00000` 就是对的；
   `0x44E00000` 会**挂死整机**（越界总线错误）。

---

## 五、显示：已排除的假设（不要再试）

| # | 假设 | 结论 |
|---|---|---|
| 1 | 窗口未使能 | ✗ 它是闸门（关掉画面会黑）|
| 2 | 地址形式（物理/MIU/总线）| ✗ 三种都试过，其中一种挂机 |
| 3 | 几何 / 尺寸 / pitch | ✗ |
| 4 | 颜色格式 / CSC | 会变画面，但不决定"内容是不是我们的" |
| 5 | 提交（FWR / Fire / 两者同置）| ✗ |
| 6 | VSYNC | ✓ 有，不是瓶颈 |
| 7 | 时钟源（ODCLK/IDCLK2）| 会变画面，不决定内容 |
| 8 | OSD 使能位 | ✓ 已定位 mux2（见上），但不决定内容 |
| 9 | 厂方 `InitGopPart` 等初始化 | ✗ |
| 10 | 透明色 / blending | ✗ |
| 11 | 驱动写 vs 用户态写 | 结果相同 |
| 12 | 启动路（recovery / boot 槽）| 结果相同 |
| 13 | bank 双缓冲切换（`BAK_SEL` bits 3:0）| ✗ |
| 14 | `HS_PIPE` 管延迟公式 | ✗（公式已从厂方内核读出：`HStart + mux*6 + 0x7C`）|
| 15 | 4K framebuffer | ✗ 方向错了（面板 ini 的 OSD 是 1920×1080 + 2× 缩放）|
| 16 | 驱动在 vmlinux 里 | ✗ 显示驱动在 **`mik.ko` / `utpa2k.ko`** 两个可加载模块里（§40）|
| 17 | 抄 Android 的 SC 配置即可出画面 | ✗ 解锁后 94.7% 逐字一致，画面仍非窗口内容（§59）|
| 18 | `GOP_MUX` 决定取数源 | ✗ 两态对照（`0x81` vs `0x42`）完全一样（§68）|
| 19 | SC 可切 DE 模式 | ✗ 目标地址 `0x1F2606xx`/`0x1F205xxx` 在 Android 真值表里也是 0 ⟹ 不存在（§62）|
| 20 | TCON 停在自测/图案模式 | ✗ 面板内容随 SoC 的 SC 写入而变 ⟹ TCON 在正常接收（§62.2）|
| 21 | 录 MDB 波形再回放 | ✗ 运行期三个接口寄存器 30 万次采样零变化（§69）|
| 22 | 用厂方 SW-I2C 读 TCON | ✗ 16 条总线全部 rc=0 且缓冲区未被写入（§62.1）|

---

## 六、关键寄存器地图（已验证）

```
GOP 实例布局：GOP_REG(off, bank) = RIU + (0x20200 + bank*0x100 + off*2)*2   （16 位寄存器）
  每个实例占 3 个 bank：OFST=全局、OFST+1=窗口、OFST+2=CSC
  实例 → bank：4G=0, 2G=3, 1G=6, 1GX=9, DW=12
  常用：gop0 → bank 0/1/2（0x1F240400 / 0x1F240600 / 0x1F240800）
        gop2 → bank 6/7/8（0x1F241000 / 0x1F241200 / 0x1F241400）

窗口寄存器（stride 0x20 字）：
  0x00 CTRL0   bit0 使能、bits7:4 颜色格式（5=ARGB8888）、bit14 混合
  0x01/0x02    缓冲地址（低/高 16 位）
  0x04 HSTR    0x05 HEND    0x06 VSTR    0x08 VEND
  0x09 pitch   0x0A alpha   0x10/0x11 ring size
全局：
  0x00 CTRL0（bit0 复位、bit10 RGB 输出、bit11 透明色、bit14）
  0x01 CTRL1（bits3:0 目标平面，2=OP0）
  0x08 GOP_INT（bit8 = VS0 状态；bit1 = VS 使能）
  0x0E RDMA_HT（只读）
  0x0F HS_PIPE（= HStart + mux*6 + 0x7C）
  0x7F GOP_BAK_SEL（bit9=FWR、bit12..15/4 = 各实例提交位）
OSD 使能：0x1F260018，**bit = 15 − opMux**（mux0=bit15 … mux4=bit11）
GOP_MUX：0x1F2405F8，3 个 3-bit 字段，字段 i = "mux i 属于哪个 gop"（本机 0x42 → mux0=gop2, mux1=gop0, mux2=gop1）
时钟：0x1F201700（gop0）、0x1F201704（gop2），bits4:2：0=ODCLK、1=IDCLK2、2=IDCLK1
时序块：0x1F262000（+0x10 = HStart，实测 0xA8=168）
MIU：总线地址 = 物理 + 0x40000000（`ARM_MIU0_BUS_BASE`），但 GOP 窗口用的是 MIU0 偏移
```

---

## 七、资产清单（都在本机，可复用）

### 文档与源码

| 路径 | 内容 |
|---|---|
| `Documentation/mstar/m7642/notes/display-write-path.md` | **主笔记 §1–§90（3224 行）**，每一步实验与依据 |
| `Documentation/mstar/m7642/notes/display-vendor-seq.md` | **2026-12-06 反汇编取证**：厂方 probe/pan_display/GFLIP 的完整序列、mux 映射更正、现场快照 |
| **`Documentation/mstar/m7642/notes/SESSION-HANDOVER.md`** | **新会话请先读这一份**：现状、已确立的事实、不要再试的、真正的缺口、常用命令、踩过的坑、资产清单 |
| `Documentation/mstar/m7642/notes/display-android-report.md` | **结题报告（2026-12-06）**：通路拓扑、已达成项、排除清单、剩余缺口、要继续需要什么 |
| `Documentation/mstar/m7642/notes/display-android-flow.md` | **18 轮自主推进的逐条实测记录 §1–§69**（含三次自我误判的更正、厂方模块结构、SC 写解锁、GPIO 表、MMIO 资源表）|
| `Documentation/mstar/m7642/notes/01..09-*.md` | eMMC/网络/USB/启动/recovery 等分册 |
| `Documentation/mstar/m7642/reference/m7642-hal/` | **TCL 的 GPL 源码**（gflip/graphic/miu/panel 的 HAL + driver 层）|
| `Documentation/mstar/m7642/reference/tcon/` | 面板 ini（`ID183_UD_VB1_8LANE_CSOT_URSA.ini`）+ `TCON183.bin` |
| `Documentation/mstar/m7642/reference/m7642-factory.dts` | 厂方设备树（28 KB）|

### 厂方内核（最有价值的工具）

```
~/coding/m7642-build/tmp/android-kernel.bin    19.7 MB  ← 从 vendor-boot.img 解出的 ARM64 Image
~/coding/m7642-build/tmp/android-kernel.elf    21.7 MB  ← 恢复符号后的 ELF（43,832 符号）
~/coding/m7642-build/tmp/syms.txt             1.7 MB   ← nm 导出的符号表
~/coding/m7642-build/tmp/pylibs/              38 MB    ← vmlinux-to-elf（可对其它镜像复用）
```

反汇编示例（关键函数地址）：

```bash
OD=~/coding/m7642-build/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-objdump
$OD -d --start-address=0xffffff80088f3024 --stop-address=0xffffff80088f3214 \
    ~/coding/m7642-build/tmp/android-kernel.elf      # _HAL_GOP_Init
```

| 函数 | 地址 |
|---|---|
| `_HAL_GOP_Init` | `0xffffff80088f3024` |
| `_HAL_GOP_UpdateReg` | `0xffffff80088f41b4` |
| `MHal_GOP_SetPipeDelay` | `0xffffff80088f3214` |
| `MHal_GOP_SetOSDBEnable` | `0xffffff80088f44c4` |
| `MHal_GFLIP_SetFlipToGop` | `0xffffff80088f13dc` |
| `MHal_GFLIP_IntEnable` | `0xffffff80088f10d4` |
| `MDrv_GFLIP_ProcessIRQ` | `0xffffff80088ef018` |
| `mstar_fb_probe` | `0xffffff80090dea00` |

> 注：Android 内核里**没有** TCON/TGEN/LPLL 驱动 —— 时序发生器是 mboot 留下的
> **自由运行硬件状态**，内核只配 GOP 窗口 + 面板上电/背光（`KApi_PNL_Cust_*`）。

### 代码

| 路径 | 内容 |
|---|---|
| `~/coding/m7642-build/kernel/linux-git/drivers/video/fbdev/mstar-gflip.c` | **新写的 mainline GOP 驱动**（能 probe、接管 framebuffer；`enable=1` 才生效）|
| `tools/host/gop-show.c` | 寄存器实验工具（`--gop/--win/--addr/--ctrl/--poke/--osdval/--trigger/--poll-int/--restore` …）|
| `tools/host/fb-pattern.c` | 四象限测试图（左上红/右上绿/左下蓝/右下白 + 黄边）|
| `tools/host/mmio-dump.c` | 寄存器/内存 dump |

---

## 八、工作流（命令照抄即可）

```bash
cd ~/coding/m7642

# 构建 + 打包 + 启动（最安全的日常循环）
tools/host/ws.sh build disp1
tools/host/ws.sh image disp1
tools/host/boot-file.sh ~/coding/m7642-build/out/m7642-disp1.img    # recovery 路，约 70 s

# 刷 boot 槽（走 Android 那条路；有风险，先跑 preflight）
tools/host/preflight.sh
python3 tools/host/mk-bootslot.py disp1
tools/host/flash-bootslot.sh ~/coding/m7642-build/out/bootslot-disp1.img

# 电源
tools/host/powercycle
```

板子上的工具（`/root/tools/`）：`gop-show`、`mmio-dump`、`mem-fill`、`fb-pattern`。

---

## 九、纪律与坑（**务必遵守**）

1. **刷机前必跑 `preflight.sh`**；只在用户明确要求时刷 —— 我曾违反，导致板子起不来、需 U 盘救援。
2. **驱动默认关闭**：`mstar-gflip` 只有 `mstar-gflip.enable=1` 才接管；因为写错一个寄存器会在联网前挂死。
3. **不要盲试寄存器地址**：`0x44E00000` 曾把整机挂死。写地址前先算准。
4. **`gop-show --gop N --win M` 的"读取"会把 ctrl 写成 `0x91`** —— 要读请用 `mmio-dump`，
   否则格式会被改回 YUV422（这是长期"绿底"的元凶）。
5. **`--poke` 只允许 GOP 块**；OSD 寄存器要用 `--osdval`。
6. **一次只改一个变量**，改完立刻确认板子还活着（`cat /proc/uptime`）+ 画面变化。
7. 不要建议"拿厂方源码"或"接串口"作为方案 —— 串口没有，厂方源码已拿到（就是 `reference/`）。

---

## 十、下一步建议（具体）

> **2026-12-07 状态：显示线已暂停（blocked）。** 阻塞条件是：厂方 88.7% 的写是运行期计算的、
> 分区里没有配置库、DWIN 捕获是空桩 ⟹ "数据有没有上屏"只能靠人眼判断。
> 解锁条件与已备好的实验见 [`notes/PAUSE-2026-12-07-display.md`](notes/PAUSE-2026-12-07-display.md)。

> **2026-12-06（18 轮自主推进后）状态：显示线已归档为研究结论，不再有可执行的软件步骤。**
> 详细结题报告见 `notes/display-android-report.md`；逐条实测记录见 `notes/display-android-flow.md` §1–§69。

**已经做到**：通路拓扑（模块级）完全查清；`utpa2k.ko` 的 1076 条寄存器操作已表化并能以内核模块回放；
时序可稳定跑到 60 Hz（`REG_GOP_INT` 实测）；SC 的写解锁序列已找到（未落地项 511 → 99）；
Android 运行态真值、GPIO 表、MMIO 资源表都已拿到。

**为什么停**：GOP 窗口的内容始终没有到达面板（纯红 / 四象限 / 100×100 小块都无反应）。
剩余缺口全部落在必须执行厂方 `utpa2k.ko` 内部逻辑的地方：

1. SC/mixer 的**每窗口基址表** —— 经 `UtopiaIoctl` 的 RPC 分发，静态分析拿不到写序列；
2. **init 阶段才写入的那 99 个寄存器** —— 运行期 MDB 接口零变化，只能在 init 时刻插入探针，
   而这需要修改 Android 系统分区（用户已明确拒绝）；
3. `utpa2k.ko` 是 **4.9 内核模块**，无法装入本 7.3 内核。

**如果将来要继续**（按可行性排序）：

* **先读 [`notes/DISPLAY-OPTIONS.md`](notes/DISPLAY-OPTIONS.md)**（2026-12-06 22:0x）：那里列出了
  归档后被推翻的两条前提、四条硬矛盾、以及三条**不需要厂方源码、不需要改 Android 分区、不需要串口**
  的未试项（核心：`HAL_SC_ip_set_ipmux` 等函数其实是普通 `ldrb/strb`，源选择寄存器在
  `0x1F205C04[7:4]` 与 `0x1F201754[5:2]`，而它们从未被回放过 —— 旧 `ko-writes.py` 只收 `strh`）；
* 拿到厂方 `kernel/fusion/mstar2/hal/m7642/` 下的 `mhal_sc.c` / `mhal_xc.c` / `mhal_gpio.c`（任何片段都有用）；
* 或者允许修改 Android 系统分区，在 init 阶段插入采样探针（探针已写好：`probe32.so`）；
* 或者把 `utpa2k.ko` 移植/仿真到本内核（工程量以月计）。

> 本机无串口、用户不接受拆机接 JTAG —— **硬件调试通道不在选项内**，不要再提。

## 十一、关键教训（写给自己）

* 我曾多次把"画面变了"当成"我们的内容显示了"——**彩色 ≠ 正确内容**。
  验证必须问可核对的具体特征（"左上是不是红块"），不能问"变了吗"。
* 我曾基于错误的判据（找状态位跳变）得出"没有 vsync"，后来推翻。
  锁存型状态位要用"清状态→看是否再置位"来判断。
* 把"改代码"和"刷机"捆在一次操作里，导致无法归因 —— 必须分开。
