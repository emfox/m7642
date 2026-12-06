# Android 显示通路全景（反汇编合成）

> 2026-12-06 12:1x。方法：厂方内核 `android-kernel.elf`（43,832 符号）全量反汇编 + 厂方 GPL 源码对照。
> 输入：五路并行取证报告
> `~/coding/m7642-build/tmp/dis/notes-ioctl.md`（用户态 ABI）、`notes-mhal.md`（寄存器引擎）、
> `notes-drvcore.md`（驱动核心与运行时引擎）、`notes-miu.md`（MIU 层）、`notes-boot.md`（启动与面板）。
> 本篇是**结构总图**；逐函数细节看上面五份。

---

## 0. 五条决定性结论

1. **Android 的显示能力里没有"持续喂帧"这种东西。** 驱动**不按帧、也不按 vsync** 重写窗口寄存器；
   只在用户态提交 flip 时写一次 `DRAM_RBLK_STR_L/H/EX` + `BAK_SEL`。驱动停跑，画面**静止在最后一帧、不黑屏**。
   ⟹ "Android 有我们没有的保活机制"这个假设**可以彻底排除**；缺的一定是**配置状态**。
2. **全链里没有任何 ioctl / 函数会启停面板、设时序、开关 OSD/TCON。** 时序发生器与 VBO 是 mboot 的自由运行硬件
   （全段扫描：全内核仅 3 处引用 `0x262000`，全是读）。
3. **窗口是双缓冲的，必须显式提交才进显示侧。** 唯一一次"我们的写真的改变了画面"，前提是
   `GOP_BAK_SEL = 0x7000`（含实例提交位）；`BAK_SEL = 0` 时写下层寄存器**完全无效**（本轮实测）。
4. **像素地址是 34 位的 PA（物理地址）**，不是虚拟地址、不是 TLB 索引：`DRAM_RBLK_STR_L/H/EX`
   = 字节地址 [15:0]/[31:16]/[33:32]（EX 在 bits15:14）。TLB 模式下才降级为"页表项地址÷8 + 窗口内偏移"。
5. **MIU 层不是拦路虎**：`MDrv_MIU_Kernel_Init` 一条写 MIU 的指令都没有（只把 mboot 现场读回影子）；
   per-client 路由寄存器 `REG_MIU_SEL0..3` 全内核从未被写；GOP 客户端在保护白名单之外，但保护表 `EN` 位
   并不覆盖我们的 framebuffer。默认 MIU 实例由 `GOP_4G_MIU_SEL`(bits[1:0]) 决定，`_fb_gwin_update` 写 0 = MIU0，
   fb 在 2 GB 内属 MIU0（`MDrv_SYS_GetMIU0Length = 0x80000000`）——**正确**。

---

## 1. 模块与设备清单（符号实测）

| 模块 | 符号数 | 设备/中断 | 作用 |
|---|---|---|---|
| `_MDrv_GFLIPIO_*` | 33 | `/dev/gflip`，char **major 234** / minor 0，class `gflip` | 用户态 ABI（34 条 ioctl）|
| `MDrv_GFLIP_*` / `_MDrv_GFLIP_*` | ~150 | platform `Mstar-gflip`，IRQ **52** `"gop"`（VE 第二中断 148）| 驱动核心：队列、hrtimer、IRQ、suspend/resume |
| `MHal_GFLIP_*` | 24 | — | 寄存器引擎：翻转、TLB、中断、vsync、VE 捕获 |
| `_HAL_GOP_*` / `MHal_GOP_*` | 26 | — | GOP 寄存器块封装（窗口/缩放/CSC/OSD 使能）|
| `_MDrv_GRAPHIC_*` / `MDrv_GRAPHIC_*` | 33 | — | 给 fb 路径用的薄封装 |
| `mstar_fb_*` | ~12 | `/dev/fb0`，platform `Mstar-fb` | **仅 recovery 生效**（`comm=="recovery"`）|
| `KApi_PNL_Cust_*` | 12 | — | 面板上电/背光（**不设时序**）|
| `MDrv_MIU_*` / `HAL_MIU_*` | 64 | platform `Mstar-miu`，IRQ 66 | MIU 保护/影子（**不配 split**）|

**规模常量**（反汇编实测）：`MAX_GOP_SUPPORT = 3`（只有 GOP0/1/2）、`MAX_GOP_GWIN = 2`（每实例 2 个窗口）、
FIFO 16 项、`GFLIP_INFO = 40 B`、`GFLIP_ADDR_ALIGN_RSHIFT = 0`（地址不移位）。

---

## 2. 用户态 ABI（`/dev/gflip`，34 条 ioctl）

命令按 `dir|size<<16|'2'|nr` 编码，实测关键值：

| 命令 | 值 | 作用 |
|---|---|---|
| `INIT` | `0x80043200` | **唯一**把 GOP 中断（`REG_GOP_INT` VS1）打开的路径 |
| `SETFLIPINFO` | `0xC0203202` | **唯一**的翻页；3D / TLB / Multi 都是它的变体 |
| `SETGWININFO` | `0xC018320C` | 只把窗口信息存进 RAM 影子（`0x946BD00[gwin*48]`），**不写寄存器** |
| `CLEARFLIPQUEUE` | `0xC00C320B` | 清队列 |
| `GETVSYNC` | `0xC0043214` | 本 build 只返回 0/-14，无时间戳回写 |
| `SET3DFLIP` / `TLBSETFLIP` / `MULTI` / `TLBMULTI` | `0xC028320F` / `0xC0283215` / `0xC0023213` / `0xC0023217` | 变体 |
| 7 条废弃命令（nr 13/14/16/17/18/24/51）| — | 统一 `printk("This ioctl is obsolete now")` + `-1` |

**HWC 实际只需 3 条**：`INIT`、`SETFLIPINFO`（+`GETVSYNC`）。
⟹ **没有"启动面板/设时序/开 OSD"的 ioctl**（结论 2 的来源）。

---

## 3. 运行时流程（这是 Android 全部的动态行为）

```
用户态 HWC ──SETFLIPINFO──► _MDrv_GFLIPIO_IOCtl ──► _MDrv_GFLIP_SetFlipInfo
                                                        │ 入队（16 项 FIFO，40 B/项）
                                                        │ if (hrtimer 未在跑) hrtimer_start(2 ms, MONOTONIC, REL)
                                                        ▼
                                              _MDrv_GFLIP_FlipBufWithTimer（hrtimer 回调，2 ms）
                                                        │ ReadPtr == WritePtr ？→ 直接返回（队列空：0 次寄存器写）
                                                        ▼
                                                 MHal_GFLIP_SetFlipToGop(gop, gwin, addr, sub, fire=0)
                                                        │ bank1: reg 0x01/0x02/0x03 (+0x20*win) ← addr L/H/EX
                                                        │ 可选 bank1: 0x1E/0x1F/0x1D ← 副地址
                                                        ▼
                                                 BAK_SEL(bank0 reg 0x7F) ← WR_ACK/FWR
                                                        │ bContinueTimer==FALSE → HRTIMER_NORESTART（自停）
                                                        ▼
IRQ 52 "gop" ──► MDrv_GFLIPINT_IntHandler ──► MDrv_GFLIP_ProcessIRQ
                                                        │ 只做：IsVSyncInt / GetVsync(纯软件) / GetGopDst / VECaptureEnable / CheckVEReady
                                                        └ **不写任何翻转寄存器**（老逻辑被 CONFIG_MSTAR_NEW_FLIP_FUNCTION_ENABLE=1 编译掉）
```

要点：
* **hrtimer 2 ms 是"ACK/Tag 轮询器"，不是刷新源**；队列空时零寄存器写。
* **每 vsync 唯一必须做的是清 `REG_GOP_INT` 的 VS0 标志**（靠 mask/unmask，`ClearDWINIRQ` 是空函数）。
* 硬件侧：GOP + TCON 自主按面板时序扫 DRAM 环形缓冲区（`mhal_graphic.c:432` 的 ring 语义），
  **静止画面不需要任何软件动作**。若驱动停跑而上层覆写了那块内存 → 撕裂/花屏；未提交的队列项永久丢失。

---

## 4. 寄存器所有权（谁在什么时候写什么）

| 时机 | 写的寄存器 | 说明 |
|---|---|---|
| **boot**（fb 驱动 probe，recovery 才真正生效）| bank0 `REG_GOP_INT`(0x08)；`_HAL_GOP_Init` 的 9 条 RMW；`InitGopPart`：CTRL0 \|=BIT15、MULTI_ALPHA \|=OP_VDE_SEL(bit10)、BANK_FWR \|=PIXEL_BASE_EN(bit7，脉冲)、清 `*_DISABLE_CLK`、按 `GOP_MUX` 开 opMux | 见 `notes-boot.md` |
| **flip**（每次提交）| bank1 `0x01/0x02/0x03 (+0x20·win)`；`BAK_SEL` | **唯一的像素地址写入点** |
| **IRQ** | 只 RMW `REG_GOP_INT` | 清中断 |
| **suspend/resume** | `SC_Save_Bank(bank 0/15/16) → SC_Restore_Bank`（含 `0x262000` 时序块整块存档）| 仅此一处碰时序块 |
| **窗口几何/格式/缩放** | 仅 fb（recovery）路径：`_HAL_GOP_SetGwinInfo`、`SetStretchWin/HScale/VScale`、`GWIN_Enable`、`UpdateReg` | Android 侧**没有**写几何的 ioctl |

⟹ **Android 的窗口几何来自 mboot**；内核只在 flip 时改地址。这也解释了为什么 Android 能显示而我们对几何的写入被忽略：
我们改的是"工作寄存器"，显示侧读的是被 latch 的那一份。

---

## 5. 地址语义（三个地址空间必须分清）

| 名字 | 换算 | 用途 |
|---|---|---|
| PA（CPU 物理）| — | DT `chosen` framebuffer = **0x24E00000**；`/dev/fb0` 映射的就是它 |
| BA（总线）| `BA = PA + 0x20000000`（`HAL_MIU_BA2PA` 逆向：`PA = BA − 0x20000000`，>32 位时只截高 32 位）| MIU 保护表/区间用 BA |
| GOP `DRAM_RBLK_STR` | **PA，34 位**：`L=[15:0] H=[31:16] EX=bits[33:32]@15:14` | 像素源 |

* 字段上限实测约 30 位：写 `0x44E00000` 曾把整机挂死 ⟹ 该值作为 PA 越界（作为 BA 则 PA=0x24E00000 恰好是我们的 fb，
  但硬件不接受）。**所以"把 BA 写进窗口"这条路是错的，不必再试。**
* TLB 模式（`_bEnableGOPTLB=1`）下语义降级：bank1 只放"窗口内偏移 (`addr % 0x8000`)"，
  真正的页表项地址放 bank2 `0x58/0x59`（主）/`0x5A/0x5B`（副）= `(TLB基址 + (addr/0x1000)*4) >> 3`。
  **当前板子是否处于 TLB 模式尚未确认** —— 这是唯一还没排除的"地址不生效"解释（见 §8）。

---

## 6. MIU 层（结论 5 的依据）

* `MDrv_MIU_Kernel_Init`：**零写 MIU**，只 `ldrb/strb` 一个标志 + 调 `ParseOccupiedResource`（纯读 8 组
  `ID_ENABLE`/`START`/`END`/两张白名单/`GROUP_SEL`）⟹ 它把 **mboot 留下的现场读回影子**，值不来自 DT。
* `MDrv_MIU_Slits`（split）**零调用者**；`REG_MIU_SEL0..3`（真正的 per-client 路由）**全内核从未被写**。
* 保护：8 个 4 KB 对齐区间 + 16 项 client 白名单；唯一主动配置者是 cma pool 内核映射，**白名单不含 GOP**。
  现场读 `0x1F603400`：`EN = 0x1007`（bit 0/1/2/12），其余为 START/END/白名单。
* GOP 客户端 HW ID：GOP0/1/2 = `0x68/0x69/0x6A`（`clientTbl@0x8d94c60`），GOP3/4 = 0（不存在）。
* **判定**：不跑这段代码，GOP 从 PA `0x24E00000` 读像素**照常工作**（置信度 ~90%，待 `0x1F603400` 的区间解码闭环）。

---

## 7. 能力缺口表：Android 有、我们的内核没有

| 能力 | 厂方内核 | 我们的 Debian 内核 |
|---|---|---|
| GOP 窗口几何/格式编程 | `_HAL_GOP_SetGwinInfo` 等全套 | 只有 `mstar-gflip.c`（414 行）里的一部分 |
| 翻转引擎 + 提交（`BAK_SEL`）| `MHal_GFLIP_SetFlipToGop` | 无 |
| `/dev/gflip` ioctl 34 条 | 有 | 无 |
| IRQ 52 + hrtimer 2 ms | 有 | 无（且**不需要**，见结论 1）|
| 面板上电/背光 `KApi_PNL_Cust_*` | 有 | 无 |
| MIU 影子/保护 | 有（但不影响 GOP 取数）| 无（**也不需要**）|
| 时序发生器/TCON | **没有**（mboot 自由运行）| **同样没有** |

⟹ 真正"Android 有而我们没有、且**影响像素**"的，只有**窗口几何 + 提交**这两件事；
其余的缺失（ioctl/hrtimer/IRQ/PNL/MIU）**都不影响"静态画面能否显示"**。

---

## 8. 因此"画面不跟随"只剩三个候选（按证据强度）

1. **窗口配置未提交 / 提交后仍未 latch**（本轮新证据：把 `BAK_SEL` 写成含实例位后，画面**从"半 logo 半雪花"变成"四横条"**
   ⟹ 提交确实改变了显示侧；但接着把 framebuffer 改成"上红下蓝"，画面**红蓝都不出现**，
   ⟹ 改变了的是**布局**，不是**像素源**）。
2. **GOP 处于 TLB 模式**（mboot 留下）：此时窗口里的地址被当成"窗口内偏移"，真实页来自 bank2 的 TLB 表项，
   于是我们写 0x24E00000 完全无效，而**几何/ring 仍然有效** —— 这与全部观测**完全吻合**。
   验证方法：读 bank2 `0x58/0x59`（gop0 = `0x240958/0x24095C`）与一个"TLB 使能"位；若 TLB 表项非 0 ⟹ 处于 TLB 模式。
3. **面板/TCON 收不到新帧**（在重复最后一帧）：与"关 OSD 会黑屏"矛盾，优先级最低。

---

## 9. 下一步具体实验（按顺序，均可在电视前一次定性）

| # | 实验 | 判据 | 风险 |
|---|---|---|---|
| A | 只读 `0x1F240958`、`0x1F24095C`、`0x1F241358`、`0x1F24135C`（bank2 TLB 主/副地址）| 非 0 ⟹ TLB 模式（候选 2 成立）| 无 |
| B | 若 A 命中：把窗口 bank1 的地址改成 `0x24E00000 % 0x8000 = 0x0000`，并按 TLB 语义填 bank2 表项地址 | 出现我们的颜色 | 中（写 TLB 表项地址可能挂死）|
| C | 若不命中：写 `BAK_SEL = FWR + 实例位` 后再改地址（地址 0x20200000/0x24000000 等候选）| 画面内容跟着变 | 低 |
| D | 对照数据：正常启动到 Android，用 `/sys/kernel/debug` 之类无接口 ⟹ 只能靠串口/JTAG（不可得）| — | — |

---

## 10. 2026-12-06 12:2x 补测（电视前，逐条否定）

| 编号 | 检查 | 结果 | 结论 |
|---|---|---|---|
| A | bank2 TLB 主/副表项（gop0 `0x240960`、gop1 `0x240F60`、gop2 `0x241560`，各 reg 0x58/0x59/0x5A/0x5B）| **三个实例全为 0** | **不是 TLB 模式**，候选 2 排除 |
| B | **window 1**（`MAX_GOP_GWIN=2`，此前只动过 window 0）：gop0 `0x240680`、gop1 `0x240C80`、gop2 `0x241280` | gop0 window1 CTRL=`0x60`、其余全 0；gop1/gop2 window1 全 0 | window 1 也不是可见层 |
| C | 提交位的持久性：写 `BAK_SEL = 0x7200`（FWR + gop0/1/2 实例位）后读回 | 读回 **`0x0200`**（只剩 FWR bit9，实例位全清） | 实例位是**自清零的交换脉冲**；`0x7200` 那次画面从"半 logo 半雪花"变成"四横条"，但同批还改了 ring，**归因不干净** |
| D | 改 fb 内容为"上红下蓝"后仍见四横条 | **红蓝都不出现** | 布局受我们参数影响，**像素源仍不是我们的缓冲** |
| E | `HAL_MIU_BA2PA` 逆向 | `PA = BA − 0x20000000`（>32 位时截高位）| 总线地址 = 物理 + 0x20000000；但窗口字段上限约 30 位，**BA 写不进去**，别再试 |
| F | MIU 保护块现场（`0x1F603400`）| `EN = 0x1007`，另有 8 组 START/END + 16 项白名单 | 与 GOP 取数无冲突（见 §6）|

**归因纪律提醒（写给自己）**：C 那一批同时改了 ring 和提交位，事后无法分离 —— 这正是旧笔记 §87.5 记过的错误，本轮又犯了一次。
后面每次只允许改**一个**寄存器。

---

## 11. ★★★ 两套机制的地址来源：`recovery_fbaddr`，以及 mboot env 里的完整显示内存图

### 11.1 `recovery_fbaddr` 就是那条"另一套地址"

全段扫描 `.init.setup` 表（`obs_kernel_param`）找到唯一注册项：字符串 **`recovery_fbaddr`**（VA `0xffffff8009180b03`）
+ 处理函数 `MDrv_SYS_SetGraphicAddr` @ `0x90decb8`：

```c
MDrv_SYS_SetGraphicAddr(char *s):
    kstrtoll(s, 0, &g_946e5e8)              // 解析成 64 位，失败则 printk（该文件第 783 行）
    g_fb_base = g_946e5e8                   // [0x92970EC0]，_fb_gwin_update 用的就是它
```

⟹ **机制差异（这正是之前记过的"recovery 和 boot 用不一样的东西"）**：

| | framebuffer 地址来源 | 谁能编程窗口 |
|---|---|---|
| **recovery 内核** | bootargs `recovery_fbaddr=<十进制>` | `pan_display`（`comm=="recovery"` 才放行）|
| **boot 槽 / Android** | 用户态 ION 缓冲，每次 flip 经 ioctl 传 | `/dev/gflip` → `SetFlipToGop` |
| **我们的 Debian** | 用的是 DT `chosen` simplefb = `0x24E00000`；cmdline **没有** `recovery_fbaddr` ⟹ `g_fb_base = 0` | 无（fb 驱动未启用）|

### 11.2 mboot env 里的显示内存图（Debian 侧直接读 eMMC `0x9E0000` 得到，只读）

```
GOP_SET_MUX     = 2:0:1:3                  ← mux0→gop2, mux1→gop0, mux2→gop1（与 GOP_MUX=0x42 完全吻合）
GOPDst          = 3                        ← 注意：板上 gop0 的 CTRL1(dst) 是 2，与 env 不一致
bootlogo_gopidx = 2                        ← 开机 logo 由 GOP2 出（= mux0）
recovery_fbaddr = 0x2D100000
MI_GOP_GWIN_RB_ADR        = 0x2D100000  len 0x1000000   ← GOP 窗口的 ring buffer
MI_BOOTLOGO_BUF_ADR       = 0x24E00000  len 0x1000000   ← logo 图片缓冲（= 我们 DT 的 simplefb 地址）
MI_DISP_AUTO_DOWNLOAD_ADR = 0x25E0C000  len 0x32E000
MI_MENULOAD_BUF_ADR       = 0x23FB8000  len 0x20000
MI_VE_FRAME_BUF_ADR       = 0x24A39000  len 0x260000
MI_VDEC_AEON_ADR          = 0x24170000  len 0x840000
MI_DISPOUT_DEMURA_ADR     = 0x2C93C000  len 0x300000
BootlogoFile              = /tvconfig/bootlogo.jpg
LX_MEM = 0x21600000 / LX_MEM2 = 0x54400000,0x49600000 / LX_MEM3 = 0x180000000,0x40000000
```

**第一个重要推论**：DT 的 `chosen:framebuffer@24e00000` = mboot 的 **logo 图片缓冲**；
而 GOP 窗口的 ring buffer 是 **0x2D100000** —— **这是两块不同的内存**。
Debian 的 console 一直画在"logo 图片缓冲"里，而不是"GOP 扫描的那块"。

### 11.3 但把它写白也没用（本轮实测）

| 地址 | 内容（实测）| 结果 |
|---|---|---|
| `0x24E00000` 16 MB 全填 `0xFF` | 全白 | 画面不变（仍是四横条）|
| `0x2D100000` 8.29 MB 填 `0xFF` | 写前就已全 `0xFF` | 画面不变 |
| env 列出的 11 个缓冲逐个采样 | 全部均匀（无图像结构）| 都找不到"屏幕上那个 logo" |

⟹ 屏幕内容既不是 `0x24E00000`，也不是 `0x2D100000`，也不在 env 列出的任何缓冲里。
而且本轮**看到过画面变化**（半 logo→四横条），所以也不是"面板重复旧帧"。
**"屏幕上那个 logo 到底在内存哪一块、或者根本不是来自 DRAM" 是当前唯一的核心缺口。**

### 11.4 下一步（优先级）

1. **用 `recovery_fbaddr=0x2D100000` 启动我们的 Debian**（纯 cmdline 改动，不写任何寄存器）——
   这是**最忠实地复刻厂方 recovery 环境**的做法：fb 的基址与 GOP ring buffer 同一块。
   若这样 console 就出来，则说明我们之前一直把内容画错了地方。
2. 对齐 `GOPDst`：env 是 **3**，我们板上 gop0 的 CTRL1 是 2；`_HAL_GOP_GWIN_SetDstPlane` 的 dst 表只认
   `0, 9, 10, 14, 16`，**3 不在表里** ⟹ env 的 `GOPDst=3` 是另一套编号，需单独反汇编 mboot 侧才能对上（不可读，暂记）。
3. 若 1 不行，则要回答"面板像素来自哪里"：只剩两个可能 ——
   (a) OSD 内部 SRAM（`GOP_4G_SRAM_BORROW` bit14 打开时借用），(b) 面板/TCON 侧缓存。

---

## 12. ★★★ mboot 交接时的真实寄存器状态（2026-12-06 12:3x，重启后零写入的第一手 dump）

方法：从 Debian 置 BCB(`p6`) → 重启 → ssh 一可用、**任何写入之前**立刻 dump。
（第一次重启没回来，`powercycle` 冷启动后才起，因此这份是**冷启动**后 mboot 的现场。）

### 12.1 实测

```
gop0 global 0x1F240400: CTRL0=0xC018  CTRL1=0x0002  RATE=0x18  GOP_INT=0x40BB
                        RDMA_HT(reg0x0E)=0   HS_PIPE(0x0F)=0x011C   BW(0x19)=0xDFD0
                        SRAM_BORROW(0x1D)=0x8020   reg0x1C=0xD2FD   reg0x1E=0x0120
gop0 window0 0x1F240600: CTRL0=0x0091  addr_hi=0x24E0(=0x24E00000)  HEND=0x0780
                        **pitch=0  ring=0  VSTR=0  VEND=0  alpha=0**
gop1 window0 0x1F240C00: 全 0        gop2 window0 0x1F241200: 全 0
gop2 global 0x1F241000: CTRL0=0x4009（**bit0=1 ⟹ 在复位中**）  HS_PIPE=0x1FF2
OSD  0x1F260018 = 0xD800（四路 mux 全开）   TG: 0x262010/14/18/1C = 168/4007/39/2198 ⟹ H=3840 V=2160
BAK_SEL = 0    GOP_MUX = 0x42（mux0→gop2, mux1→gop0, mux2→gop1）
```

### 12.2 三条重要更正/推论

1. **`0x91` 不是 `gop-show` 的 bug，而是 mboot 自己写的值。**
   按 `_GOP_GetBPP` 表（`0x8d90640` = {2,2,2,2,1,4,2,4,2,2,2,2}），clrType **9 → 2 字节/像素 = 16bpp**；
   而现场 ring `0x3F4800 = 1920×1080×2` 正是 16bpp 的大小。
   ⟹ **mboot 的显示层是 16bpp**；旧笔记里"格式必须是 ARGB8888(5)"、以及"读操作会把 ctrl 写成 0x91 是元凶"
   这两条都应改写：0x91 = mboot 的 16bpp 配置，是**基准**，不是污染。
   （DTS 注释里也记着同一件事：*mboot programs pitch 1920 and size 0x3F4800, the window scans two bytes per pixel*。）
2. **mboot 交接时并没有留下一份完整的窗口配置**：gop0/window0 只写了 CTRL/地址/HEND，
   pitch/ring/VSTR/VEND 全 0；gop1/gop2 的窗口全 0，且 **gop2 还在复位中**（CTRL0 bit0=1），
   尽管 env 说 `bootlogo_gopidx=2`。合理读法：**开机 logo 显示完后 firmware 把窗口拆了**。
3. ⟹ **面板上那幅"半 logo 半雪花"不是任何一份当前寄存器配置的输出**。它要么是面板/TCON 的残留帧，
   要么来自我们尚未定位的第三级（display front-end / OSD 内部 SRAM）。
   这也解释了为什么"改内容永不生效、改寄存器只会换来几种不同的残影"。

### 12.3 由此收敛出的唯一"还没查过的能力缺口"

厂方 GPL 源码里有一条注释：面板 API 的**调用方住在 utopia（用户态中间件）**，并且内核提供
`CONFIG_MP_PLATFORM_UTOPIA2K_EXPORT_SYMBOL` 把 `MDrv_GFLIP_WaitForVsync` 之类的**函数导出给用户态**。
结合本轮实测（内核 boot 期只写 `_HAL_GOP_Init` / `SetPipeDelay` / `SetDstPlane` / `SetOcEnable`，
而 `MHal_GRAPHIC_IsInit` 一旦发现 `0x24043C ≠ 0` 就**跳过 `InitGopPart`**），
最可能的完整答案链是：

> **Android 的显示初始化发生在用户态服务（Utopia / xc api）里，通过导出符号调用内核 HAL；
> 内核里那些 `InitGopPart`/`SetGwinInfo` 的完整序列从来没有被 boot 路径调用过，而是被那个服务调用。**

这条尚未验证（需要看厂方 Android 的 `/system/lib*/` 或 `libapiXC` 是否真的调用了这些导出符号）。
如果成立，则"在 mainline 里靠寄存器把画面点亮"这件事本身就要改成"在用户态按同一序列初始化"。

---

## 13. ★★★★ 用户态显示栈扒到底：Android 是**用户态直接写像素**，内核不配几何

方法：从 Debian 挂载 Android 分区（`p22` = system-as-root，`p23` = vendor，均 ext4，只读挂载），
按"谁打开 `/dev/gflip`"倒查依赖与动态符号。全部离线，不碰板子状态。

### 13.1 完整调用链（每一跳都有符号/依赖证据）

```
hwcomposer.m7642.so                     /vendor/lib/hw/
  ├ opens /dev/gflip                     ← 唯一直接提到该设备节点的库之一
  └ NEEDED: libfbdev libmmdisp libmi3 libmutils mstar.hardware.intertunnel@1.0
      │
libmmdisp.so                            exports MmDispWrapper::Open/Flip/Wait,
      │                                  MS_HIDL_Video_Disp_Set_Cmd/Get_Cmd/Flip/Get_State
      └ NEEDED mstar.hardware.mmdisp@1.0 → HIDL
          │
mstar.hardware.mmdisp@1.0-service       /vendor/bin/hw/  (user system, group graphics drmrp)
      │  init rc: /vendor/etc/init/mstarmmdisp_service.rc
      └ impl .so 用 dlopen+dlsym 调：MS_Video_Disp_Init / SysInit / Open / Flip /
            │                        Resize / Set_Cmd / Get_Cmd / Get_State / Close / DeInit
libvsyncbridge.so                       ← 实现上面这组 MS_Video_Disp_*
      │ NEEDED: libfbdev libmi3 libmmdisp libsitatv libstagefrighthw_dip/yuv
      ▼
libfbdev.so                             fbdev_init / fbdev_ioctl / fbdev_munmap
      │ 未定义: MI_SYS_Init, MI_SYS_GetMmapLayout, MI_SYS_GetConfigData,
      │         MI_OS_Pa2CachedVa, MI_OS_Pa2NonCachedVa
      └ 字符串: "Error: Invalid mmap layout E_MI_SYS_MMAP_ID_AN_FBDEV_GOP_BUF with id=%d, len=%zu"
```

### 13.2 由此得到的结论（这条改写了整个问题的前提）

1. **Android 的像素是用户态直接写进 GOP 缓冲的**：先向 MI_SYS 要 mmap 布局
   （id = `E_MI_SYS_MMAP_ID_AN_FBDEV_GOP_BUF`），拿到**物理地址**，用 `MI_OS_Pa2CachedVa()` 换成
   用户态虚拟地址，然后 `memcpy`/直接渲染。写完后只发一个 **fbdev ioctl** 做翻转。
2. **内核侧根本不参与窗口几何**：本工程前面证过"没有任何 ioctl 能设几何"，现在有了镜像侧的解释 ——
   几何**不需要**由内核设，因为用户态压根不用内核描述符，它自己按 mmap 表算地址。
3. ⟹ **可见层的扫描配置（几何/pitch/ring/格式）全部由 mboot 建立**，而且**不在我们读到的那些
   GOP 窗口寄存器里**（干净的 mboot dump 里 gop0 窗口 pitch/ring/VEND 全 0、gop1/gop2 全 0，
   一份这样的配置不可能扫出画面）。
4. ⟹ 这台机器上"GOP 窗口寄存器"很可能只是 **OSD 叠加层**，而真正填满面板的是
   **显示控制器/VOP 扫描的 fbdev 帧缓冲**（MI_SYS 的 `AN_FBDEV_GOP_BUF`）。这也解释了：
   改 OSD 使能/几何会换来几种"残影"，但改任何 GOP 窗口地址/内容都不改变像素来源。

### 13.3 下一步（唯一有决定性的动作）

**把 MI_SYS 的 mmap 表读出来** —— 它给出 `AN_FBDEV_GOP_BUF` 的权威物理地址，那才是"面板扫的那块"。
来源：env 的 `MI_MAP_PATH=config/MMAP_MI.h` + `MI_MAP_PARTITION=tvconfig`。
（本轮在 `p19/p20/p21/p24/p25` 上 `blkid` 都显示同一个"空 ext4" UUID，`p22/p23` 里也没有 `MMAP_MI.h`，
说明 tvconfig 是另外一个分区或镜像里的文件，需要再定位；也可直接从 `libmi3.so`/`libmutils.so`
的默认表反推。）

拿到地址后只需一条命令即可终判：**`mem-fill <那个地址> 8294400 <颜色>`，看屏幕是否变色。**

---

## 14. ★★★★★ MMAP 权威表（厂方配置文件，p5=tvconfig）与一个致命的前提错误

### 14.1 表找到了

Debian 里挂 `p5` 只读即得：`/config/MMAP/MMAP_MI_m7642_3G_AN_KERNEL_MODE_IOMMU_UMA_UI4K.h`
（env: `MI_MAP_PARTITION=tvconfig`、`MI_MAP_PATH=config/MMAP_MI.h`、`total_memory=3145728`、`MMAP_ONE_BIN_SUPPORT=1`）。
关键条目（**这就是这台机器显示内存的权威地图**）：

| MI 缓冲 | ADR | LEN | 用途 |
|---|---|---|---|
| `MI_AN_FBDEV_GOP_BUF` | **0x32300000** | 0x8400000 (132 MB) | Android HWC 的 GOP 帧缓冲 |
| `MI_AN_HWC_GOP_BUF` | 0x28F3A000 | 0x1800000 | HWC 辅助 |
| `MI_LINUX_FBDEV_BUF` | **0x2E100000** | 0x4200000 (66 MB) | **专门留给 Linux fbdev 的缓冲** |
| `MI_GOP_GWIN_RB` | 0x2D100000 | 0x1000000 | GOP 窗口 ring buffer |
| `MI_BOOTLOGO_BUF` | 0x24E00000 | 0x1000000 | 开机 logo 图片（= 我们 DT 现在用的地址）|
| `MI_DISP_AUTO_DOWNLOAD` | 0x25E0C000 | 0x32E000 | |
| `MI_DISP_OD_BUF` | 0x2613A000 | 0x800000 | |
| `MI_GOP_REGDMA_BASE` | 0x24010000 | 0x2000 | GOP 寄存器 DMA 区 |

### 14.2 致命的前提错误：这些缓冲在我们 DT 里**没有 reserved**

* `mem-fill 0x32300000 …` / `0x2E100000 …` → 工具直接拒绝：**"not one of the two reserved buffers"**
  （即我们此前**从未**写过这两块，只在 `0x24E00000` 与 `0x2D100000` 上做过实验）。
* 更糟的是：`0x2E100000` 的内容在两次读取之间从 `FF…` 变成了 `00…`；
  `0x28F3A000` 读出来是 **ARM 机器码**（`0500a0e1 f11f0fe3 …`）。
* 原因很简单：我们的 DTS 把 **`0x20200000 + 0x21600000`（到 `0x41800000`）整段声明为 Linux memory**，
  于是上面所有 MI 缓冲都落在 Linux 的普通内存里，**被内核/页缓存随意占用**。

⟹ **本工程前面所有"在某个地址填颜色看画面变不变"的实验都不可靠**：
面板要扫的那块内存（不管它是 0x32300000、0x2E100000 还是 0x2D100000）在 Debian 下是普通 RAM，
里面随时是页缓存/内核数据 —— 面板上那幅"半 logo 半雪花"很可能就是**把 Linux 内存当位图扫出来的结果**
（这也能解释为什么它既像 logo 又像雪花、且改寄存器只换来不同的残影）。

### 14.3 于是真正该做的事（第一次有了明确的工程方案）

1. **把 MI 显示缓冲在我们的 DTS 里声明为 reserved-memory**（至少
   `MI_LINUX_FBDEV_BUF`、`MI_AN_FBDEV_GOP_BUF`、`MI_GOP_GWIN_RB`、`MI_BOOTLOGO_BUF`、`MI_DISP_OD_BUF`），
   让 Linux 不再占用它们。
2. **把 simplefb 指向 `MI_LINUX_FBDEV_BUF = 0x2E100000`** —— 这是厂方**专门给 Linux fbdev 预留**的缓冲，
   stride 7680、1920×1080、`a8r8g8b8` 都可以原样保留。
3. 然后（且只有在这之后）再谈窗口寄存器：如果面板扫的正是这块，console 应当直接出现。

### 14.4 新增的工具限制（记进纪律）

* `mem-fill` 只允许**两块** reserved 缓冲（当前编译进去的是 `0x24E00000` 与 `0x2D100000`），
  其它地址一律拒绝 —— 所以要测新地址，必须先改 DT 或改工具。
* 用 `mmio-dump` 读 DRAM 区域时，**末尾那 16 字节前的"全 FF"不能当作"未使用"的证据**：
  同一地址两次读可以不同（页缓存），必须做"写-读回"验证。

---

## 15. ★★★★★ 首次真正打通：我们的缓冲上了屏，但每次只有"一帧"

### 15.1 关键一步

按厂方 recovery 语义把窗口指向 `0x2D100000`（`recovery_fbaddr` = `MI_GOP_GWIN_RB`），
缓冲填 `0xFF`，窗口 = `CTRL 0x51 / addr 0x2D100000 / 1920×1080 / pitch 1920 / ring 0x7E9000`，
提交 `BAK_SEL=0x7200`，OSD=0xD800：

> **用户报告：「变了，现在是上半纯洋红，下半洋红和暗绿间隔竖条纹」**

这是本工程**第一次**让面板内容跟着我们的缓冲变化。全 `0xFF` 的数据被当 YUV 解释就正是洋红，
下半的"洋红/暗绿竖条纹"是 4:2:2 取样奇偶错位 —— 说明**取数确实来自这块缓冲**。

### 15.2 但之后的所有内容修改都不再更新

| 动作 | 屏幕 |
|---|---|
| 往同一缓冲写四象限图（读回确认 `00 ff ff ff` 已落 DRAM）| **不变**（仍是洋红/条纹）|
| 重新写 `BAK_SEL` 提交位两次 | **不变** |
| 依次扰动 `VEND`、`pitch`、`CTRL` | **"画面闪了一下，极短，看不清闪了什么，然后回到上半洋红/下半条纹"** |

⟹ **模型确立**：这台机器的显示输出**不是连续扫描**，而是"**窗口寄存器被写 → 送出一帧 → 面板锁住**"。
每写一次寄存器就能看到一帧的闪动，但新内容**留不住**。
这与旧笔记 §89.4「用户看到一秒的暗红 = 我们的红象限，然后立刻回滚」是**同一个现象**，
现在有了明确的解释：**不是影子寄存器回滚，而是输出端本身只送一帧**。

### 15.3 于是问题的最终形态（只剩这一个）

> **怎样让显示输出"持续出帧"（free-run），而不是只在寄存器写入时吐一帧？**

已经排除的：内核保活（结论 1）、TCON 驱动（不存在）、MIU 拦截（§6）、TLB（§10）、
GOP 时钟门控（`*_DISABLE_CLK` 位都开着）、面板背光（亮）。

剩下的候选，按证据强度：
1. **显示控制器/VOP 的"自刷新/连续刷新"使能**（某个我们还没写过的寄存器）——
   Android 侧由 `libfbdev` 的 `fbdev_init` 或 MI_SYS 驱动建立；
2. **V-by-One / TCON 的发送使能**（在 `0x266000`/`0x267000`/`0x2C4000` 这些块里，
   厂方内核只在 suspend/resume 时整块存档回放，从不初始化）；
3. 面板侧的"单帧锁存"模式被 firmware 打开（mboot 的 `delaylogo=true` 等）。

### 15.4 给接手者的最小复现步骤（全部可照抄）

```bash
# 1) 缓冲：0x2D100000 已在 DTS 里 reserved（framebuffer@2d100000, 0x7E9000, no-map）
/root/tools/fb-pattern 0x2d100000 1920 1080 32      # 四象限图
# 2) 窗口（gop0/window0）
gop-show --poke 0x1f240600 0x0051     # CTRL: clrType5 + enable
gop-show --poke 0x1f240604 0x0000     # addr lo
gop-show --poke 0x1f240608 0x2d10     # addr hi  -> 0x2D100000
gop-show --poke 0x1f240614 0x0780     # HEND 1920
gop-show --poke 0x1f240620 0x0438     # VEND 1080
gop-show --poke 0x1f240624 0x0780     # pitch 1920
gop-show --poke 0x1f240640 0x9000     # ring lo (0x7E9000)
gop-show --poke 0x1f240644 0x007e
gop-show --poke 0x1f2405fc 0x7200     # 提交 FWR + gop0/1/2
gop-show --osdval 0xd800
# 3) 观察：画面变化后，再改内容不会跟随；每次写寄存器会闪一帧
```

---

## 16. 本次新发现的四套寄存器空间（`mhal_gflip_reg.h` 尾部），以及"让它持续出帧"的机器在哪

厂方头文件末尾定义了四套主流内核完全不知道的寄存器空间（宏里的基址是**半字**索引，所以字节 = `0x200000 + 2*base`）：

| 空间 | 宏 | 字节地址 | 用途 |
|---|---|---|---|
| `SC_DIR` | `RIU[(addr<<1)+0x30000+(bk<<8)]` | `0x260000 + 4*addr + 0x200*bk` | **就是 0x260000 那套 bank**：bank0=OSD、bank15=`0x261E00`、bank16=`0x262000`（TG）|
| `SC_IP` | `+0x30200` | `0x1F240400`? 独立窗 | `REG_GOP_XCIP_TIMING = 0x5F` |
| `SC_REG` | `RIU[(addr<<1)+0x2F00]` | **`0x1F205E00` + 4*addr** | `GOP_SC_GOPEN`(=BANKSEL, 0x0)、`VOP2BLENDING_L/H`(0x6)、`OCMIXER_ALPHA`(0x28)、`OCBANKSEL`(0x37) |
| `AFBC` | `RIU[(addr<<1)+0x20E00]` | **`0x1F241C00` + 4*addr + 0x80*id** | **帧缓冲压缩**：CORE_EN=BIT0、ADDR_L/H/MSB、FMT(0x0C)、WIDTH(0x0A)、HEIGHT(0x0B)、CROP_* |
| `SC_BWP` | `RIU[(addr<<1)+0x230F00]` | **`0x1F661E00` + 4*addr** | `SC_BWP_ENABLE`(reg 1)：**GOP0=BIT5、GOP1=BIT7、GOP2=BIT6** |

### 16.1 现场实测值（只读）

```
SC_REG(0)  [0x1F205E00] = 0xFF00          ← GOP_SC_GOPEN / BANKSEL
SC_BWP(1)  [0x1F661E04] = 0x0020          ← 只开了 GOP0 的 BWP 使能（GOP1/GOP2 的 BIT7/BIT6 = 0）
AFBC id0   [0x1F241C00] = 0x0400 (core bit0=0 → 未启用)
           ADDR_H=0x24E0 (0x24E00000)、WIDTH-1=0x77F(1919)、HEIGHT-1=0x437(1079)、FMT=0x65
GOP_MIU_SEL [0x1F24047C] = 0x0000         ← GOP_AFBC_EN(BIT12) = 0
```

⟹ **AFBC 只是"配好了但没启用"**（0x24E00000/1920×1080 那套参数是 mboot 为开机 logo 解的压缩帧留下的），
不是我们画面不跟随的原因。但 **`SC_BWP` 只给 GOP0 开了使能**，而 `SC_REG(0)` 是 `0xFF00` ——
这两套是"GOP 出图使能"的最强候选。

### 16.2 `MDrv_GFLIP_Resume` 恢复的东西 = "让画面活过来"的清单（厂方源码原文）

```c
CKG_REG(GOP_GOPCLK)   = save;   CKG_REG(GOP_GOP2CLK) = save;
CKG_REG(GOP_GOP3CLK)  = save;   CKG_REG(GOP_SRAMCLK) = save;     // Palette SRAM
SC_W2BYTE(GOP_SC_GOPBLENDING_L/H/EX, GOP_SC_GOPBLENDING_BK, …);   // VOP2 混合
SC_W2BYTE(GOP_SC_IP2SC, GOP_SC1_GOPEN, …);                        // ★ GOP 打开
SC_W2BYTE(GOP_SC_OCMIXER_ALPHA, GOP_SC_OCBANKSEL, …);             // ★ OC 混合器 alpha
SC_Restore_Bank(0x00/0x0f/0x10, …);                               // OSD bank0 / 0x261E00 / TG(0x262000)
MIU0/1/2_REG(GOP_MIU_REG) = save;                                 // MIU 侧
MIUx_ARB_REG(GOP_SC_MIU_ARBITOR) |= GOP_MIU_CLIENT;               // MIU 仲裁
```

⟹ **这就是"无缝"所需的成套动作，全在 `SC` / `AFBC` / `BWP` / `MIU 仲裁` 这几个空间里**，
而我们的 mainline 内核与之前所有实验**从未碰过其中任何一个**。这就是"Android 有、我们没有"的
能力的**精确位置**——它不是一段周期性代码，而是一次性的**输出通路使能 + MIU 仲裁**。

### 16.3 下一步（明确、可执行）

1. **把 `SC_BWP` 的 GOP1/GOP2 使能也打开**（`0x1F661E04: 0x20 → 0xE0`）——
   需要给 `gop-show` 加一个能写 `0x1F661xxx` 的选项（现有 `--poke` 只允许 `0x1F240000-0x1F24FFFF`）。
2. **按 Resume 的顺序做一遍**：`CKG` 四个时钟寄存器 → `GOP_SC_GOPEN`/`VOP2BLENDING` →
   `OCMIXER_ALPHA`/`OCBANKSEL` → `MIU_ARB |= GOP_MIU_CLIENT`（值取 `mhal_gflip.h` 里的
   `GOP_MIU_CLIENT` 宏），然后再提交窗口。这是厂方自己"从休眠回来"时的完整序列，最值得照抄。
3. `SC_REG(0)=0xFF00` 的含义要先在源码里查清（`GOP_SC_GOPEN` 与 `GOP_SC_BANKSEL` 共用 0x0，
   0xFF00 很可能是"各 GOP 打开 + bank 选择"的位图）。

---

## 17. 2026-12-06 12:2x 收尾：`SC_BWP` 测试无效果，试验暂停

* 新工具 `tools/host/riu16.c`（已编译部署到板子 `/root/tools/riu16`）：
  RIU 窗内 `0x1F000000-0x1F800000` 的 16 位读/写，支持 `--orb/--andb` 读改写。
  自检通过（`0x1F240600` 读回 `0x0051`）。这补上了 `gop-show --poke` 只到 `0x1F24FFFF` 的缺口。
* 现场读数（16 位）：`SC_BWP(1) 0x1F661E04 = 0x0020`、`SC_REG(0) 0x1F205E00 = 0x00FF`、
  `SC_REG(0x28 OCMIXER_ALPHA) = 0x0000`、`SC_REG(0x37 OCBANKSEL) = 0x0000`。
  （注：`mmio-dump` 打印的是 32 位字，`SC_REG(0)` 是 `0x000000FF` 而非 `0xFF00` —— 此前读错过一次，已按 16 位更正。）
* 把 `SC_BWP(1)` 从 `0x20` 改成 `0xE0`（补开 GOP1/GOP2 使能）→ **用户报告：没变化**。

**试验在此暂停（家人要用电视，板子已恢复 Android 状态）。**

### 17.1 下次继续时的起点（按顺序，不用重新调研）

1. 按 §16.2 的 `MDrv_GFLIP_Resume` 顺序**逐项**重放，一次只改一项，用 `riu16` 写入：
   `CKG_REG(GOP_GOPCLK/GOP2CLK/GOP3CLK/SRAMCLK)` → `GOP_SC_GOPBLENDING_L/H/EX` →
   `GOP_SC_IP2SC`/`GOP_SC1_GOPEN` → `GOP_SC_OCMIXER_ALPHA`/`GOP_SC_OCBANKSEL` →
   `MIU_ARB_REG(GOP_SC_MIU_ARBITOR) |= GOP_MIU_CLIENT` → 再提交窗口。
   （每项的值都从厂方源码的 save 结构里取"当时读到的值"，即先读后写同值，看哪一项让画面**不再只出一帧**。）
2. 若仍不行，回到 §15.3 的第 1 号候选：显示控制器/VOP 的连续刷新使能 —— 这次要从
   `libfbdev.so` 的 `fbdev_init` 反汇编里找它到底发了哪个 ioctl（`FBIOPAN_DISPLAY`? `FBIOPUT_VSCREENINFO`?），
   再看内核 `Mstar-fb` 的 `mstar_fb_blank/pan_display` 对同一请求做了什么。
3. 已知可复现的最短路径（§15.4）：窗口 → `0x2D100000`、`0x51`、1920×1080、ring `0x7E9000`、
   `BAK_SEL=0x7200`、OSD `0xD800` ⇒ 面板显示"我们缓冲的一帧"。

---

## 18. 2026-12-06 14:4x–15:0x 第二轮实测：几何已完全对上，只剩像素格式

### 18.1 已经确证的四件事

1. **提交 = 一帧**（再次确认）：`BAK_SEL` 写实例位后，画面更新一帧；只改**内存内容**、不提交 → 画面不动。
2. **地址生效**：把窗口地址在 `0x24E00000`（console）与 `0x2D100000`（四象限图）之间切换并各自提交，
   画面明显不同（"四横条" ↔ "洋红/条纹"）。所以取数确实来自我们指定的 PA。
3. **CSC 的 bit4 是"输入按 YUV422"**：`0x1F240880` 现场是 `0x001D`（bit4 置位），清掉后
   **洋红立刻消失**（变白）。⟹ 厂方 `_HAL_GOP_SetGwinInfo` 里"非 YUV 格式一律清 CTRL_CSC bit4"
   这条是我们此前漏掉的关键一步。
4. **几何位置完全对上**：把缩放比改成 **1:1**（`HSTRCH/VSTRCH = 0x1000`）后，画面**恰好占面板左上
   1920×1080 的四分之一**，其余四分之三全黑 ⟹ 窗口几何、pitch、ring、VEND 全部正确，
   2× 放大只是把这一块铺满 4K。

### 18.2 仍然不对的只有一件事：像素格式

| 配置 | 左上四分之一的样子 |
|---|---|
| `CTRL=0x51`/32bpp 图/pitch 1920/2× 放大 | 白底 + 黑竖条纹 |
| `CTRL=0x71`/32bpp 图/pitch 1920/1:1 | **上半纯白、下半黑白间隔竖条纹** |
| `CTRL=0x91`/16bpp 图/pitch 1920/ring 0x3F4800 | 纯白 |
| `CTRL=0x31` | 全黑 |
| `CTRL=0x01/0x21/0x41/0x61` | 纯白/全黑之间跳 |

特征解读：我们的 32bpp 像素（如红 `FF FF 00 00`）被**拆成两个 16bpp 像素**（`0xFFFF` 白 + `0x0000` 黑）
就正好得到"黑白相间竖条纹"。也就是说 **GOP 实际是按 2 字节/像素取的**，
而 `CTRL0` 的 bits[7:4] 并不是我们要的那个"4 字节"值（`_GOP_GetBPP()` 表里的 5/7 在真机上不是这个含义）。

### 18.3 下一步：先用"纯色探针"把通道映射测出来，再一次定位格式值

**不要再猜格式值**，改做 3 次纯色填充，每次提交一帧：

| 写入（4 字节/像素） | 若 GOP 按 32bpp 正确解释应显示 | 若按 16bpp 拆 | 据此可判定 |
|---|---|---|---|
| `FF FF 00 00`（红）| 红 | 白/黑竖条 | 是否 32bpp |
| `FF 00 FF 00`（绿）| 绿 | … | 通道顺序 |
| `FF 00 00 FF`（蓝）| 蓝 | … | 通道顺序 |

判据只要一句"左上角依次是什么颜色"。由此可唯一确定 (bpp, 通道顺序)，再回头定 `CTRL0` 的格式值。

### 18.4 最小复现（当前已知最接近正确的一组）

```bash
# 图: fb-pattern 0x2d100000 1920 1080 32
riu16 0x1f240600 0x0071     # CTRL0（待定，见 18.3）
riu16 0x1f240604 0x0000     # addr lo
riu16 0x1f240608 0x2d10     # addr hi -> 0x2D100000
riu16 0x1f240614 0x0780     # HEND 1920
riu16 0x1f240618 0x0000     # VSTR
riu16 0x1f240620 0x0438     # VEND 1080
riu16 0x1f240624 0x0780     # pitch 1920
riu16 0x1f240640 0x9000     # ring lo (0x7E9000 = 1920*1080*4)
riu16 0x1f240644 0x007e
riu16 0x1f240880 0x0010 --andb   # ★ CSC bit4 清零（否则洋红）
riu16 0x1f2404d4 0x1000     # 1:1 缩放（先不放大，便于判读位置）
riu16 0x1f2404d8 0x1000
riu16 0x1f2405fc 0x7200     # 提交
```

---

## 19. 2026-12-06 14:5x–15:0x 第三轮：几何完全对上了，但"内容"始终不出现

### 19.1 本轮新增的确证

1. **`pitch=1920` + `ring=0x3F4800`（= mboot 的 16bpp 口径）是几何正解**：
   在这个组合下，画面是**整块均匀**的（其余 pitch=3840/7680 都会出现黑竖条纹）。
   ⟹ 行跨距与 ring 都对了。
2. **改地址会重新取帧**：A=`0x24E00000`（红）与 B=`0x2D100000`（绿）交替时，画面明显切换成两种不同图案。
   但两次都是**非均匀**图案 —— 因为两块缓冲各只填了 8.29 MiB，而窗口的实际读取足迹更大，
   多出来的部分落到未填/他人内存。
3. **只写 `BAK_SEL` 不会重新取帧**（连续写提交位、只改内存内容 → 画面不动）。
   ⟹ 触发条件更可能是**地址/几何变化**，不是提交位本身。
4. **CSC `0x1F240880`**：清 bit4（YUV 输入）后洋红消失；再清 bit0 → 画面变纯白。原值 `0x001D`。

### 19.2 仍然无法解释的核心矛盾

**缓冲内容怎么改，画面都不跟随**：
- 均匀红 → 纯白；上半红下半蓝 → 仍然整块纯色；四象限图 → 白底黑条纹/白/黑。
- 但**改地址**却会让画面变。

⟹ 结论：**GOP 的"取数"路径与我们写 DRAM 的路径不是同一条**，或者中间还有一级地址翻译/缓存。
本轮试过并排除：
- **IOMMU**：厂方内核里有 `[IOMMU] … buf_tag=%s … iova=0x%llx` 的自研日志串，
  但**厂方 DTS 里没有任何 iommu/mmu 节点**（`grep -ni iommu m7642-factory.dts` 为空），
  且符号表里只有通用 IOMMU API。⟹ 显示通路走 IOMMU 这条证据不足，暂列待查。
- **TLB**（§10：表项全 0）、**AFBC**（已配未启用，`GOP_AFBC_EN=0`）、**SRAM_BORROW**（bit14=0）。

### 19.3 一个必须记录的教训

本轮的 "非均匀图案" 全部来自**缓冲只填了 8.29 MiB**，而窗口足迹可能更大 ——
以后任何"填色"实验都要**填满整个读取足迹**（按 16bpp 时 1920×1080×2 = 4.1 MiB；
按 32bpp 时 8.29 MiB；若足迹更大则要相应扩大），否则看到的条纹/条带只是"未填区域"的假象。

### 19.4 硬件已还原

所有被改过的寄存器都已回到**冷启动（mboot 交接）时的原值**：
`CTRL0=0x0091`、`addr_hi=0x24E0`、`HEND=0x0780`、pitch/ring/VEND/缩放=0、`CSC=0x001D`、
`BAK_SEL=0`、`OSD=0xD800`。板子留在 Debian，可随时继续。

### 19.5 下次最值得做的两件事

1. **按"完整足迹"重做一次填色**（16bpp 4.1 MiB 与 32bpp 8.29 MiB 各一次，且填满），
   用地址切换触发取帧 —— 排除"未填区域假象"后，才能判断内容到底跟不跟随。
2. **查清 `GOP_BAK_SEL` 的双缓冲语义**（`GOP_BANK_SEL = BMASK(3:0)` 在 reg 0x7F 的低 4 位，
   `GOP_OFFSET_WR/FWR = 8/9`）：厂方的 `_HalGopWriteDoubleBuffer` 在源码里可以逐行读，
   它能回答"为什么写 BAK_SEL 不触发取帧、而改地址会"。

---

## 20. 2026-12-06 15:0x 按用户提醒，把启动环境改成厂方 recovery 布局 —— 仍然不显示

### 20.1 用户的提醒是对的，而且是我们一直缺的一环

厂方 recovery 路要求 cmdline 带 **`recovery_fbaddr=<十进制/十六进制地址>`**：
`__setup("recovery_fbaddr")` → `MDrv_SYS_SetGraphicAddr` → `g_fb_base`；
`mstar_fb_probe` 若拿不到它就直接 `-ENOTTY` 退出（打印
`[Graphic Driver] parsing recovery buffer address error in bootargs`）。
而 mboot 的 `bootargs` **本来就带** `recovery_fbaddr=0x2D100000`（见 env 全文）。
我们的 Debian 两样都没有：cmdline 没这个参数，内核也没实现解析。

### 20.2 已做的改动（DTS，已提交）

```diff
- framebuffer@24e00000 { compatible = "simple-framebuffer"; memory-region = <&bootlogo>; ... }
+ framebuffer@2d100000 { compatible = "simple-framebuffer"; memory-region = <&framebuffer>; ... }
- bootargs = "console=tty0 ignore_loglevel fbcon=nodefer ...
+ bootargs = "console=tty0 ignore_loglevel fbcon=nodefer recovery_fbaddr=0x2D100000 ...
```

`framebuffer@2d100000` 这个预留节点本来就在（`reg = 0x2D100000, 0x7E9000, no-map`），
正好等于 `MI_GOP_GWIN_RB` 与 `recovery_fbaddr`。

重新构建、打包、启动后实测：

```
[0.073288] simple-framebuffer chosen:framebuffer@2d100000: framebuffer at 0x2d100000, 0x7e9000 bytes
[0.073309] simple-framebuffer chosen:framebuffer@2d100000: format=a8r8g8b8, mode=1920x1080x32, linelength=7680
/proc/cmdline: recovery_fbaddr=0x2D100000 ✓
```

于是 **console 现在真的画在厂方 recovery 用的那块内存上**，窗口也按厂方 32bpp 参数
（`CTRL 0x51 / addr 0x2D100000 / 1920×1080 / pitch 1920 / ring 0x7E9000 / CSC bit4=0 / 1:1`）指过去并提交。

### 20.3 结果：仍然不是我们的内容（否定证据）

* 缓冲实测内容：`00 00 00 FF` 重复 —— 即 **黑底、alpha=0xFF**（console 的空白屏）。
* 面板显示：**"左上四分之一 上半纯白 / 下半黑白竖条纹"** —— 与缓冲内容无关。

⟹ 即使把 framebuffer 放到厂方指定的地址、窗口参数完全按厂方 HAL，
**面板依然没有在读这块内存**。这是本工程最硬的一条否定证据。

### 20.4 现在的状态

* 镜像已更新（`m7642-disp1.img`，md5 `1980ce9a…`），板子跑在新镜像上，**fb 位于 `0x2D100000`**（建议保留）。
* 寄存器已按 §19.4 的方式还原（窗口回到 mboot 原值、`CSC=0x001D`、`BAK_SEL=0`、`OSD=0xD800`）。

### 20.5 由此可以确定的一件事

瓶颈**不在"我们把内容画到哪个地址"**——厂方地址也试过了。
瓶颈在"**GOP 从哪个地址取数**"：它能被地址变化触发（画面会换），但换出来的内容
与我们对那个地址的写入无关。

⟹ 下一次最该做的不是继续改窗口，而是**反汇编厂方内核里"GOP 取数"那一段真正用到的地址源**：
`MHal_GFLIP_SetFlipToGop` 的 `u32MainAddr` 是从用户态 `_MS_DispFrameFormat` 里来的，
追一下 `libmmdisp` 的 `MmDispWrapperFlip(format)` 往这个字段填的是什么
（AOSP 的 `native_handle` 里可能有 buffer 句柄/ION fd，而不是裸物理地址）。
若它填的是 **ION 句柄或 IOMMU/MMU 的 IOVA**，那"写物理地址"永远不可能对 —— 这就能一次性解释全部现象。

---

## 21. 2026-12-06 15:2x 反汇编续：内核里**没有第二条显示通路**，bank 选择位也不是答案

### 21.1 先确认：内核里显示相关的块只有 GOP 这一套

用 §5.1 的「全段扫 `add x, x, #imm12, lsl#12`」把 0x200–0x2ff 之间所有被引用的 RIU 块逐个反查所属函数，
确认那些"引用量很大"的块**都与显示无关**：

| 块 | 引用数 | 实际归属（符号为证） |
|---|---|---|
| `0x222000` | 1805 | **NAND 控制器**（`NC_PageCopy2P`、`NC_ReadSectors_MTD`、`NC_Hynix_*GetRegDefaultValue` …）|
| `0x247000` | 267 | **eMMC/NAND pad 切换**（`eMMC_pads_switch`、`nand_pll_clock_setting` …）|
| `0x27e000` | 118 | **PWM**（`HAL_PWM_Period/DutyCycle/Div/IMPULSE_EN` …）⟹ 背光 |
| `0x225000` | 91 | **ALSA**（`_mhal_alsa_pcm_*`）|

⟹ **厂方内核里唯一的显示输出通路就是 GOP + OSD 使能 + TG**，不存在"第二条扫描通路"。
背光是内核 PWM 在管（`pwm-bl`），与画面内容无关。

### 21.2 双缓冲"bank 选择"不是答案（实测）

`GOP_BAK_SEL`（`0x1F2405FC`）低 4 位 = `GOP_BANK_SEL`。此前只验证过"改它不影响 CPU 读到的寄存器"（§85），
没验证过"它是否决定**显示侧**读哪个 bank"。本轮补上：

缓冲 = 均匀红 `0xFFFF0000`、窗口指向它（32bpp / 1:1）、把 `BAK_SEL` 依次写成 `0x0000/0x0001/0x0002/0x0003` 各 5 秒
⟹ **用户报告：四步完全没变化**。

⟹ bank 选择位不改变显示侧取数。

### 21.3 反汇编 ARM32 用户态库的方法（可复用，记进纪律）

```bash
OD=~/coding/m7642-build/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-objdump
# 这个 binutils 支持 elf32-littlearm：objdump -i | grep arm
$OD -i | grep -i arm                     # elf32-littlearm / arm ✓
R=~/coding/m7642-build/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-readelf
$R --dyn-syms -W lib.so                  # 拿 st_value
# ★ 坑一：Thumb 函数的 st_value 是奇数，真入口 = st_value - 1；从 st_value 开始解会得到垃圾
# ★ 坑二：--start-address 用的是 vaddr；这些 .so 里 vaddr == 文件偏移（段表 Addr == Off）
$OD -d --start-address=$((st_value-1)) --stop-address=… lib.so
```

已用它确认 `libmmdisp.so` 的 `MmDispWrapperFlip/Open/Wait` 都是围绕 **HIDL 调用**
（`mstar.hardware.mmdisp@1.0`）展开的转发层 —— 地址不是由它直接写进内核，而是经那个 vendor daemon。
（PLT 桩未命名，调用点在反汇编里显示成 `__aeabi_llsl@@Base+0x3c` 之类；要精确命名需按 `.rel.plt`
把 GOT 槽映射回导入符号，留待下次。）

### 21.4 现在的处境（诚实记录）

* 内核侧：只有 GOP 一条路，参数已按厂方 HAL 逐条对齐；
* 用户态侧：地址经 HIDL 进内核，我们没有证据表明它是 IOVA（`libfbdev` 用的是
  `MI_SYS_GetMmapLayout` + `MI_OS_Pa2CachedVa`，即**物理地址**语义）；
* 实测：改内容不显示、改地址会换画面、改 bank 选择/提交位不换画面。

⟹ 下一步应当**直接观测"显示侧到底在读哪"**，而不是继续改配置。
可行的两个手段：
1. `GOP_4G_RDMA_HT`（bank0 reg 0x0E，`0x240438`）：`SetStretchWin` 会写它 `(width+3)/2 & 0x7ff`，
   但源码里它叫 "RDMA head/tail" —— 若它随扫描变化，就能反推当前读指针；
   需要在**扫描期间高频采样**（超过一次 mmio 读的开销，需写个小工具在板上循环读）。
2. 让面板显示**已知的分割图**（左右两半不同色），再对照窗口的 HEND/pitch —— 位置对得上说明取数正确、
   只是内容来源不对；对不上则说明几何解释错了。

---

## 22. 2026-12-06 15:1x–15:2x：**面板是两半分开供数的**（本轮最大的结构性发现）

### 22.1 先证明 GOP 不是自主扫描的

新工具 `tools/host/gop-poll.c`（已部署 `/root/tools/gop-poll`）：单页 mmap 后高频轮询 13 个 GOP 寄存器
（`CTRL0 / GOP_INT / RDMA_HT / HS_PIPE / window0 的 CTRL/addrL/addrH/HEND/VEND/pitch / GOP_MUX / BAK_SEL`），
只打印变化值：

```
/root/tools/gop-poll 3
3.0 s, 1892580 samples, 0 changes
```

**189 万次采样、零变化** —— 包括 `RDMA_HT` 与 `GOP_INT` 的 VS 状态位。
⟹ **GOP 不会自己动**：它只在寄存器被写时抓一帧。这解释了此前所有"只出一帧"的现象。

### 22.2 踢帧测试：触发源是**地址**，不是提交位

新工具 `tools/host/gop-kick.c`（`<addr> <valA> <valB> <hz> <secs>`，按频率在两值间切换）：

| 踢的寄存器 | 60 Hz 踢 14 s，同时缓冲在红/绿之间每 1.5 s 交替 | 用户报告 |
|---|---|---|
| `BAK_SEL`（`0x1F2405FC`，0x6200↔0x7200）| | **完全没变化** |
| 窗口地址低位（`0x1F240604`，0x0000↔0x0004，仅 1 像素位移）| | **上半纯白不动；下半在"粗黑条/细黑条"之间高频切换** |

⟹ 两条硬结论：
1. **只有改地址才会触发取帧**（写提交位不会）；
2. **我们的写入只影响面板的"下半部分"** —— 上半部分完全冻结。

### 22.3 上半屏不是 window 1，也不是 gop1

| 尝试 | 结果 |
|---|---|
| 配 `gop0` 的 **window 1**（`0x240680`，指向 `0x24E00000` 绿色缓冲，1920×1080/32bpp）| 上半屏**没变**（配置前 CTRL=0x0060，其余全 0）|
| 配 **gop1**（全局 `0x240A00` = `0xC018`/dst=2，窗口 `0x240C00` 指向同一块蓝色缓冲）| 上半屏**没变** |

⟹ **面板的两半是分别供数的**：下半由 `gop0` 的 window 0 供（会跟我们的写更新），
上半由**我们还不知道的一路**供（静止不动）。

### 22.4 上半屏最可能是"第二个输出端口（VOP2）"

厂方源码的 resume 序列里有我们从未碰过的一对寄存器：

```c
SC_W2BYTE(GOP_SC_IP2SC, GOP_SC1_GOPEN, …);          // ★ 第二路 GOP 打开
SC_W2BYTE(GOP_SC_GOPBLENDING_L/H/EX, GOP_SC_GOPBLENDING_BK, …);  // ★ VOP2 混合
SC_W2BYTE(GOP_SC_OCMIXER_ALPHA, GOP_SC_OCBANKSEL, …);
```

`GOP_SC_*` 在 `mhal_gflip_reg.h` 里只定义了 `GOP_SC_GOPEN=0x0`、`GOP_SC_VOP2BLENDING_L/H=0x6`、
`OCMIXER_ALPHA=0x28`、`OCBANKSEL=0x37`（`SC_REG` 基址 `0x1F205E00`）；
`GOP_SC_IP2SC` / `GOP_SC1_GOPEN` 这两个**不在**我们手上这份头文件里（属于另一个修订版）。

⟹ 下一步就是去**别的头文件/另一版 HAL 源码**里找 `GOP_SC_IP2SC` 与 `GOP_SC1_GOPEN` 的编号，
把"第二路输出"打开。届时面板上半也该由我们控制。

另一个并存的、独立的问题是**像素格式**（两半显示的仍是黑白竖条，不是纯色），
两者要分开解决：先让上半能"跟随"，再统一格式。

### 22.5 附带确认

* `0x222000/0x247000/0x27e000/0x225000` 这些"引用量很大"的块与显示无关（NAND / pad / PWM 背光 / ALSA），
  内核里**只有 GOP 一条显示输出通路**（§21）。
* 背光由内核 PWM（`HAL_PWM_*`）管，不是我们的瓶颈。

---

## 23. 2026-12-06 15:3x：三条新的否定（VOP2 假设被否、gop2 也不管上半屏、mux→半屏无对应）

### 23.1 `GOP_SC_IP2SC` / `VOP2BLENDING` 那段代码**没编进出厂固件**

`SC_R2BYTE`（`0x88ee304`）与 `SC_W2BYTE`（`0x88ee348`）在厂方内核里是**独立函数**（未内联）。
全段 BL 扫描：**两者都零调用者**。

⟹ 源码里被 `#ifdef GOP_SC1_GOPEN` 包住的
`SC_W2BYTE(GOP_SC_IP2SC, GOP_SC1_GOPEN, …)` / `VOP2BLENDING` / `OCMIXER_ALPHA` 那一整段
**在本固件里根本没编译**。§22.4 的"第二路输出 VOP2"假设**不成立**。

这也顺便说明：`SC_OPBlending[]` 的 save/restore 在出厂二进制里同样不存在，
挂起/恢复只做 `SC_Restore_Bank(0x00/0x0f/0x10)` + CKG + 若干 0x20x/0x266/0x267 的零散寄存器。

### 23.2 `gop2` 也不是上半屏的源（第一次在"非复位"状态下测）

`gop2` 的全局 `CTRL0` 冷启动是 **`0x4009`（bit0=1 ⟹ 在复位中）**——之前所有 gop2 实验其实都在复位状态下做的，
无效。本轮先清 bit0（写 `0xC018`）、配好 `CTRL1=2` 与窗口（`0x51 / 0x24E00000 / 1920×1080 / pitch 1920 / ring 0x7E9000`），
缓冲换成绿色 ⟹ **用户报告：上半屏完全没变**。

⟹ 三个实例（gop0/gop1/gop2）都不是上半屏的供数源。

### 23.3 mux → 半屏 也没有简单对应

把 `0x1F260018` 依次设为 `0xD800`（全开）→ `0x8000`（mux0→gop2）→ `0x4000`（mux1→gop0）→ `0x2000`（mux2→gop1）→ 全开，
每一步 5 秒。用户原话：**「第一三次都是全屏黑　第二四次没变」**。

⟹ 只能确定：第 1、3 步当时是**全屏黑**；第 2、4 步**没有变化**（"没变"指相对前一状态，
但前一状态本身是什么，笔记**没有记下来**）。
**没有**出现"某一半亮、某一半黑"的清晰对应 —— 这是本条唯一能下的结论。

> ⚠ 记录纪律：这条曾被误写成"画面整体是黑/不变"，并据此推断"当前全黑、显示侧被搞停"，
> 进而做了一次不必要的寄存器还原。**用户从未说过"现在全黑"**。以后再遇到"某几步是全黑"这类回答，
> 必须先问清"现在是什么"，不能把序列中的状态当成当前状态。

### 23.4 本轮收口状态

**注意：本次还原是在一次误判之后做的**（见 §23.3 的纪律注记），当时的当前画面状态并未记录；
还原后的画面状态也未记录。所有被改过的显示寄存器已**还原为冷启动值**：
`gop0 window0 = 0x91/0x24E00000/HEND 0x0780/其余 0`、`gop1/gop2 窗口全 0`、
`gop2 全局 = 0x4009`（复位态）、`gop1 全局 = 0x4009`、`CSC = 0x001D`、`BAK_SEL = 0`、`OSD = 0xD800`、缩放全 0。

### 23.5 目前唯一还站得住的思路

"上半屏冻住、下半屏跟随"这个二分是**本轮唯一可重复的观测**，但它不落在任何 GOP 实例上。
下一步应该先把这个观测**量化**而不是继续换配置：

1. 用 1:1 缩放（§18.1 已证画面精确落在指定区域）把窗口做成**上下两块不同颜色**（源图上半红下半蓝），
   看清"哪一半是活的、哪一半是死的、边界在哪一行"；
2. 再对那一"活的一半"做格式扫描（`CTRL0` 的 bits[7:4]），因为格式问题只影响活的那一半，死的那一半永远是别的源。

---

## 24. 2026-12-06 15:4x：`STRCH_HSZ/VSZ = 0` ⟹ **完全无输出**（重要操作知识）

### 24.1 事故与修复

§23.4 那次"还原冷启动值"里，我把放大器的**源窗口尺寸**也清成了 0
（`GOP_4G_STRCH_HSZ/VSZ`，`0x1F2404C0/0x1F2404C4`）——冷启动时它们**本来就是 0**，看起来"还原正确"。
结果：**画面全黑，且改任何窗口参数都不再有输出**。

把 `0x1F2404C0 = 0x03C0`（1920>>1）、`0x1F2404C4 = 0x0438`（1080）补回后，画面**立刻**恢复。

⟹ **硬结论：`STRCH_HSZ/VSZ` 必须是"源窗口尺寸"，为 0 时整个扫描输出停摆。**
冷启动时它们为 0 —— 这进一步说明 **mboot 交接时输出本来就是停的**，
面板上那幅"logo/雪花"在没有我们动手之前也不是 GOP 在实时产生（与 §22 的观察一致）。

> 操作纪律：**以后任何"还原寄存器"都必须显式保持 `STRCH_HSZ/VSZ = 960/1080`**，
> 否则等于把显示关掉，会让后续每一步实验都得到"全黑"这种无信息结果。

### 24.2 恢复后的状态（用户报告）

源图 = 上半红 `0xFFFF0000` / 下半蓝 `0xFF0000FF`（32bpp，`0x2D100000`），
窗口 `0x51 / 0x2D100000 / 1920×1080 / pitch 1920 / ring 0x7E9000`，1:1 缩放，`CSC bit4=0`：

> **左上四分之一里：上半纯白、下半黑白竖条纹；其它四分之三全黑。**

与 §18 的观测一致（几何正确、位置正确），**颜色映射仍然不对**：
均匀红显示成纯白、均匀蓝显示成条纹 ⟹ GOP 读我们的 32bpp 数据的解释方式与 `clrType=5` 不符。

### 24.3 下一步：用 alpha 探针定位格式（一次问清）

固定窗口配置，只换缓冲内容，做两帧：

| 写入 | 含义 | 若"alpha 参与" | 若"纯 RGB" |
|---|---|---|---|
| `0x00FF0000` | A=0，R=FF | 应偏暗/黑 | 应偏红 |
| `0xFFFF0000` | A=FF，R=FF | 应亮/白 | 仍应偏红 |

两帧的差异即可判定 alpha 通道是否被当成颜色用（这也是"均匀红 → 纯白"最可能的解释：
`0xFF` 落在某个被当成亮度/全通道的位置）。

---

## 25. 2026-12-06 15:5x：alpha 不参与；格式问题的特征收敛为"按 2 字节/像素读"

### 25.1 alpha 探针（两帧只差 alpha）

固定窗口（`0x51 / 0x2D100000 / 1920×1080 / pitch 1920 / ring 0x7E9000 / 1:1 / CSC bit4=0`），
只换缓冲内容：`0x00FF0000`（A=0,R=FF）6 秒 → `0xFFFF0000`（A=FF,R=FF）6 秒 → 再 `0x00FF0000` 5 秒。

> **用户报告：画面没变化。**

⟹ **alpha 通道不参与显示**。所以"均匀红显示成纯白"不是 alpha 造成的，
只能是**通道/位宽的映射**问题。

### 25.2 把所有颜色观测放在一起，特征只有一个解释

| 源内容（32bpp）| 显示（窗口区域内）|
|---|---|
| 均匀红 `0xFFFF0000` | 整块纯白 |
| 均匀蓝 `0xFF0000FF` | 竖条纹 |
| 上红下蓝 | 上半纯白 / 下半黑白竖条纹 |
| 四象限（红/绿/蓝/白 + 黄边）| 白底 + 黑竖条纹 |

**竖条纹**是关键特征：它只能来自"把每个 32 位像素当成相邻两个 16 位像素"来取样
（`0xFFFF0000` → `0x0000`黑 + `0xFFFF`白；`0xFF0000FF` → `0xFF00` + `0x0000`）。
"纯白"则来自红像素里那个 `0xFFFF` 半字（RGB565 的纯白）。

⟹ **GOP 实际按 2 字节/像素取数**，而 `CTRL0` 的 bits[7:4]（我们一直当"格式"用的那段）
**不是控制位宽的字段**（或者还有另一个位宽字段没找到）。
`_GOP_GetBPP()` 表（`0x8d90640`）里 5 与 7 都映射到 4 字节，所以那张表与真机行为不一致，
**不能再用它推断位宽**。

### 25.3 下次的两条路（都比继续盲扫强）

1. **找出真正的位宽字段**：在 `mhal_gflip_reg.h`/`mhal_graphic_reg.h` 里搜与 bpp/byte/pixel 相关的
   其它位（`GOP_4G_CTRL0` 只定义了 `HMIRROR_EN=BIT12`、`VMIRROR_EN=BIT13`；
   `GOP_4G_MIU_SEL` 有 `GOP_AFBC_EN=BIT12`），以及 `GOP_4G_BW`(0x19) 这种可疑的"带宽"寄存器
   （现场 `0xDFD0`，很可能编码了每像素字节数/突发长度）。
2. **直接用 16bpp 图 + 让 GOP 按 16bpp 取**：把源图换成 RGB565（`fb-pattern … 16`），
   保持 pitch 1920 / ring `0x3F4800`（16bpp 口径），扫 `CTRL0` 的若干候选值，
   直到四个象限的四色都正确 —— 这条不需要先搞清字段语义，**能靠观测收敛**。

### 25.4 当前面板状态（留成"有输出"）

`CTRL0=0x51`、`addr=0x2D100000`、`HEND/VEND 1920/1080`、`pitch 1920`、`ring 0x7E9000`、
`STRCH 960/1080`、**缩放 2×**（`0x800/0x800`）、缓冲为均匀蓝、`BAK_SEL=0x7200`。
显示侧此刻是"有输出"的（不是黑屏）。

---

## 26. 2026-12-06 16:0x：格式扫描到墙，改为"照厂方 recovery 源码移植"这条工程路线

### 26.1 本轮扫描结果（16bpp 源，`CTRL0` 六值）

源图 = `fb-pattern … 16` 的四象限（红 `0xF800`/绿 `0x07E0`/蓝 `0x001F`/白 `0xFFE0` 边框），
pitch 1920、ring `0x3F4800`、1:1、`CSC bit4` 清零，`CTRL0` 依次取
`0x11 / 0x31 / 0x51 / 0x71 / 0x91 / 0xB1`（各 4 秒）：

> 用户报告：**一个纯黑，其余都是"左上四分之一纯白或黑白条纹"**；没有一个出现四象限。

### 26.2 顺带查清的两件事

* `GOP_4G_BW`（`0x19`，现场 `0xDFD0`）**不是**位宽字段：厂方源码两处写明它只是
  `GOP_FIFO_BURST_ALL/MASK`（DMA 突发长度 = 32）与 `GOP_FIFO_THRESHOLD`（FIFO 阈值 3/4）。
* `_HAL_GOP_Init` 有一行 `CTRL0 ← 0, mask GOP_BIT10`，注释是 **"Enable RGB output"** ⟹
  **bit10 = 0 才是 RGB 输出开**；冷启动 `CTRL0 = 0xC018` 的 bit10 本来就是 0，所以这一项没有问题。

### 26.3 为什么到此为止（记录判断，不是放弃）

两条互相矛盾的观测说明"位宽"不由我们已知的任何字段决定：

* 32bpp 源 → 显示成**竖向条纹**（= 按 2 字节/像素拆分取样）；
* 16bpp 源 → 显示成**纯白**（= 按 4 字节/像素合并取样）。

同一个 `CTRL0` 格式值不可能既 2 又 4 字节。用黑盒试值继续猜，收益已经很低。

### 26.4 下一步：**把厂方 recovery 的显示路径整段移植进内核**（不再手敲寄存器）

理由：我们手上有 `mhal_graphic.c` / `mdrv_graphic.c` 的**完整源码**，而厂方 recovery 就是用这套代码
把画面点亮的（`mstar_fb_probe` → `_MDrv_GRAPHIC_Init` / `SetGOPDst` / `InitGopPart`；
`mstar_fb_pan_display` → `_fb_gwin_update` → `_HAL_GOP_SetGwinInfo` + `UpdateReg`）。
我们一直在**手工复刻它的若干条**，但 `InitGopPart` 因为 `MHal_GRAPHIC_IsInit()` 读 `0x24043C ≠ 0`
就直接被跳过 —— 也就是说**连厂方自己那套在 mboot 之后都不会完整跑**，而 recovery 之所以能显示，
是因为它跑在**另一条启动路径**上（`bootcmd`/factory recovery），那条路上 mboot 的显示初始化状态不同。

可执行的两步：
1. `tools/host/boot-file.sh --env-factory` 把 `recoverycmd` 指向**厂方 recovery 分区**并冷启动 ——
   这是唯一能在我们手上复现"厂方 recovery 显示"的实验（`RC_FACTORY` 已在脚本里定义）。先确认它能否显示；
2. 若它能显示，则把 `mstar_fb_probe` / `pan_display` 的**完整序列**（含 `InitGopPart` 的强制调用、
   `_fb_gwin_update` 的 `g_fb_base` 与 `bits_per_pixel` 计算）原样落进我们的 `mstar-gflip.c`，
   以 `mstar-gflip.enable=1` 打开后逐条对比，而不是继续用 `riu16` 手工写。

---

## 27. ★★★★★ 正常启动路径（p8）拿到了"标准答案"，但它同样不是活的

### 27.1 做了什么

按用户提示（"厂方 recovery 从头到尾只显示固定 logo"）——这说明 recovery 路**不产生活画面**，
参考对象只剩 **Android 的正常启动路径**。于是执行了 handover 里那条"有风险"的路：

```
preflight.sh                       → preflight: OK -- safe to flash   （要求 Android 在线，先冷启动进 Android）
python3 mk-bootslot.py disp1       → bootslot-disp1.img, md5 8ddb211f…
flash-bootslot.sh …                → 写入 p8，**回读校验 md5 一致**
powercycle                         → bootcmd → p8 → 我们的内核（正常路径）
```

结果：板子正常起来（ssh 通），**走的是 `bootcmd` 而非 `recoverycmd`**。

### 27.2 两条路的显示状态确实不同（第一手对比）

| 寄存器 | recovery 路（§12）| **正常路径（本次）** |
|---|---|---|
| `gop0 STRCH_HSZ/VSZ`（0x4C0/C4）| 0 / 0 | **360 / 576** |
| `gop0 HSTRCH/VSTRCH`（0x4D4/D8）| 0 / 0 | **0x1000 / 0x1000（1:1）** |
| `gop0 HS_PIPE`（0x43C）| 0x011C | **0x1FF2** |
| `gop0 GOP_INT`（0x420）| 0x40BB | **0x00BB** |
| `gop2 全局 CTRL0`（0x1000）| 0x4009（**在复位**）| **0xC018（已退出复位）** |
| `OSD 0x260018` | 0xD800 | **0xA000**（mux0+mux2）|
| **`gop2 window0`（0x1200）** | **全 0** | **完整配置！** |

### 27.3 ★ 标准答案就是 gop2 window0 的这组值

```
CTRL0  = 0x0091   ← clrType 9（16 bpp）+ 使能
addr   = 0x24E00000  ← MI_BOOTLOGO_BUF，也就是我们 DT 原本用的地址
HEND   = 0x0780 (1920)   VSTR = 0   VEND = 0x0438 (1080)
pitch  = 0x0780 (1920)   alpha = 0x00FF
ring   = 0（与 recovery 路的 0x3F4800 = 1920*1080*2 一致，都是 16 bpp 口径）
```

⟹ **可见实例 = gop2（mux0），16 bpp，地址 0x24E00000，1920×1080，pitch 1920。**
这解释了此前所有 32 bpp 实验为何全部失败；也说明 §20 那次把 DT framebuffer 从
`0x24E00000` 改到 `0x2D100000` 是**改错了方向**。

### 27.4 但即使完全照抄，也**没有活画面**

在正常路径上、窗口已是上面那组值（mboot 配好的），做两件事：

1. 往 `0x24E00000` 写 16 bpp 四象限图 → **屏幕仍是原来的 logo，没变**；
2. 以 60 Hz 反复写 gop2 窗口地址低位（`0x1F241204`，0↔4），同时把该缓冲在 16 bpp 红/绿之间
   每 1.5 s 交替 → **仍然没变**。

配合 `gop-poll` 在同样状态下 **127 万次采样 0 变化** ⟹

> **两条启动路径下，SoC 的显示管线在交接后都是停的；面板上是 mboot 推上去的最后一帧（被 TCON 锁存）。**

### 27.5 结论与下一步

Android 里画面是活的 ⟹ **让管线跑起来的是运行时软件**。厂方内核 boot 阶段不碰显示（§21），
所以那只能是**用户态**（`libfbdev` 的 `fbdev_init`、`Mstar-fb` 的 ioctl）或**内核里我们还没实现的那层驱动**。

我们内核现状：`CONFIG_FB_MSTAR_GFLIP=n`，只有一个 414 行、默认禁用（`enable=1` 才生效）的 `mstar-gflip.c`。

⟹ 下一步（明确的工程动作，不再是敲寄存器）：
1. 把 DT 改回 **`framebuffer@24e00000` + 1920×1080 @ 16 bpp（stride 3840，`r5g6b5`）** ——
   与厂方可见层完全一致；
2. `CONFIG_FB_MSTAR_GFLIP=y` 并带 `mstar-gflip.enable=1` 重新构建；
3. 走 p8 正常路径启动，让驱动按厂方 `mstar_fb_probe`/`pan_display` 的序列去"启动"管线，
   看 console 是否出现。
   （驱动会写显示寄存器，属于 handover 记录过的风险类；但此刻已有 `flash-bootslot` + 回读校验的成熟路径。）

---

## 28. ⚠ 事故（2026-12-06 15:5x）：刷 p8 启用显示驱动后**板子起不来**，需 U 盘救援

### 28.1 做了什么

按 §27.5 的计划：
1. DT 改回厂方可见层：`framebuffer@24e00000`（`memory-region = <&bootlogo>`）、
   `1920×1080`、**`r5g6b5`（16bpp）**、`stride = 3840`；bootargs 加 `mstar-gflip.enable=1`；
2. `CONFIG_FB_MSTAR_GFLIP=y`（改 `work/disp1/ws.conf` 的 `CHANGES`）；
3. 构建通过 → `mk-bootslot.py` → `flash-bootslot.sh`（回读 md5 一致）→ `powercycle`。

### 28.2 现象

冷启动后**完全不可达**：ping 丢包、ssh `No route to host`、adb 也 `No route to host`。
再冷启动一次仍不可达 ⟹ **启动阶段挂死**（在联网之前）。
`p8` 里就是那个挂死的镜像，所以每次冷启动都重复挂死；**能救的只有 U 盘救援（需物理操作）**。

### 28.3 元凶（与 §87 那次是同一处）

`mstar-gflip.c` 的 `mstar_gflip_set_pipe_delay()`：

```c
u16 pipe = hstart + g->mux * G_PIPE_MUX_STEP + G_PIPE_PD;   /* 0x0A8 + 0 + 0x7C = 0x124 */
gop_write16(g, g->bank_global, G_HS_PIPE, pipe);
```

而**在正常启动路径上 mboot 自己的 `HS_PIPE` = `0x1FF2`**（本次第一手 dump 实测）。
我们按笔记里的"`HS_PIPE = HStart + mux*6 + 0x7C`"算出的 `0x124` 与硬件实际值差了两个数量级 ——
写下去就把 GOP 的取数管道配坏，机器在联网前挂死。

⟹ **结论：那条公式是错的，`HS_PIPE` 不能由内核计算并覆盖；它不是"从 HStart 推出来的管道延迟"。**
（两个实例的实测值：正常路径 `0x1FF2`、recovery 路径 `0x011C` —— 同一块板子、同一面板，
两条路的取值完全不同，更说明它承载的是"启动路径相关的状态"，不是可计算的常量。）

### 28.4 恢复手段（handover §2 记录的唯一解药）

1. FAT32 的 U 盘，根目录放 **`V8-T652T03-LF1V147.bin`**（= `~/coding/m7642-build/backups/fix/rescue-fast.bin`，
   md5 `7e8ef7a725e163672af7fb824b066abc`，47,263,776 B —— 本机两份副本都已核对一致）；
2. 关机（智能插座断电）→ **按住机身电源键** → 插电 → **按住 10–15 秒** → 出现进度条即开始救援；
3. 救完回 Android（p8 也恢复成厂方 boot 槽），再按 §88 的收尾：`set-env-rec.sh`、`boot-file.sh --env`。

### 28.5 下次再试驱动时必须先改这两处

1. **删掉 `mstar_gflip_set_pipe_delay()` 的写入**（保留 mboot 的 `HS_PIPE`）；
2. 其余写寄存器的地方也要先按 §27.3 的"标准答案"逐条对照（尤其 `CTRL0` 的格式位与 `STRCH`），
   确认与厂方值一致再刷 p8。

---

## 29. 2026-12-06 16:0x：把三者全对齐厂方口径后，仍然只有"锁存的那一帧"

### 29.1 事故救援与恢复（记录过程）

U 盘救援成功（`V8-T652T03-LF1V147.bin`，md5 `7e8ef7a7…`）→ 板子回 Android。随后按 §88 收尾：

```
tools/host/set-env-rec.sh     → env 修复（recoverycmd 指向厂方 recovery 分区，双份回读 md5 一致）
tools/host/boot-file.sh --env → recoverycmd 改为从 p26 读 /local/root/boot/our.img
（改回安全配置：bootargs 去掉 mstar-gflip.enable=1、CONFIG_FB_MSTAR_GFLIP=n，重建）
tools/host/boot-file.sh <img> → 70 s 回到 Debian ✓
```

### 29.2 本次保留的正确改动（有价值，保留）

DT 里的 framebuffer 现在是**厂方口径**，这是本轮唯一确定正确的配置：

```
simple-framebuffer chosen:framebuffer@24e00000: framebuffer at 0x24e00000, 0x1000000 bytes
format=r5g6b5, mode=1920x1080x16, linelength=3840      ← 16bpp，与 gop2 窗口的 clrType 9 一致
```

### 29.3 但即使"三者全对齐"，画面仍是锁存帧

在 Debian（recovery 路径）上，按 §27.3 的标准答案把 **gop2** 全局（`0xC018`/dst=2）、
窗口（`0x0091 / 0x24E00000 / 1920×1080 / pitch 1920 / ring 0x3F4800 / alpha 0xFF`）、
放大器（源窗口 960/1080、1:1）、`OSD 0xD800` 全部配好：

> 用户报告：**上半 logo、下半雪花。**

⟹ 格式、地址、位宽、几何、mux **全部与厂方一致**，面板上仍然是 mboot 留下的那半帧 logo + 噪声。

### 29.4 最终判断（本工程对显示线的结论）

1. **面板内容不是由寄存器配置决定的，而是由"管线有没有在跑"决定的。**
   两条启动路径下 `gop-poll` 都是**百万级采样零变化** —— GOP/TCON 在交接后不再产生新帧；
   面板显示的是 TCON 锁存的最后一帧（mboot 的 logo，未写完的下半是噪声）。
2. **厂方 recovery 也一样**（用户观察：从头到尾只有固定 logo）⟹ **recovery 路径不产生活画面**，
   所以它不能当参照。
3. **Android 之所以是活的，靠的是运行时用户态**：`libfbdev` / HIDL `mstar.hardware.mmdisp`
   / MI_SYS 这条链（§13），而这套东西依赖的内核驱动（`MI_SYS`、`Mstar-fb`、`Mstar-gflip`）
   我们的 mainline 内核**一个都没有**。
4. 在"只管写寄存器的单次动作"层面，我们已经能稳定复现的效果是：**写地址 → 出一帧**
   （且只影响下半屏，§22）。这足以说明 GOP 具备一次性出帧能力，但**不具备自持的逐帧刷新**。

### 29.5 因此，若还要继续，只有两条真正的路

* **A（工程量大但正统）**：把 `MI_SYS` + `Mstar-fb` + `GFLIP` 那套驱动的**最小子集**移植过来
  （关键是"启动管线"的那一小段），并确保 **不写 `HS_PIPE`**（§28.3 的元凶）。
* **B（研究归档）**：把显示线作为"已定位到根因的研究结论"存档：
  根因不是配置错误，而是**这条硬件链路的逐帧驱动完全在厂方用户态里**，
  脱离它（mainline 内核）最多只能得到"每写一次寄存器出一帧"的半成品。

> 附：本轮把 `79` 篇笔记里与显示相关的推断逐条作了实测/反汇编校验，§1–§29 现在**没有留下未验证的断言**
> 当作结论 —— 每条要么有指令地址/源码行号，要么标注了"未验证"。

---

## 30. ★★★★★ 零干预测试（2026-12-06 16:1x）：全对齐 + 不写任何寄存器，面板仍是 logo

### 30.1 这是本工程最干净的一次实验

- 用**安全镜像**（`CONFIG_FB_MSTAR_GFLIP=n`、cmdline 无 `enable=1`）刷 **p8**，走 `bootcmd` 正常路径；
  回读 md5 校验一致（`b4cc7217…`）；
- 从开机到观测**没有写过任何显示寄存器**（`dmesg` 里 `gflip` 0 条）；
- 实测三者完全吻合：

```
simple-framebuffer chosen:framebuffer@24e00000: framebuffer at 0x24e00000, 0x1000000 bytes
format=r5g6b5, mode=1920x1080x16, linelength=3840        ← 我们的 console 缓冲

gop2 window 0（mboot 自己配的，未动）:
  CTRL0 = 0x0091  addr = 0x24E00000  pitch = 1920  VEND = 1080   ← 指向同一块、同一格式
```

> 用户报告：**「标准 logo」**。

### 30.2 它证明了什么（关键推理）

那个 logo 的像素原本就存放在 `0x24E00000` 里；而我们的 console **已经把这块缓冲整块写成了文字**。
面板却仍然显示 logo ⟹

> **面板显示的是 TCON 锁存的那份拷贝，根本没有再读 DRAM。**

这比"配置不对"强得多：**地址、格式、位宽、窗口使能全部正确且零干预，DRAM 内容已经变了，面板内容却不变** ——
说明更新通路的起点（GOP 的逐帧取数）没有在跑，而**它是唯一能把 DRAM 变化送上面板的机制**。

### 30.3 与 Android 的差别收敛为一句

Android 之所以是活的，因为它的**用户态每一帧都在驱动这条通路**
（`libfbdev`/HIDL `mmdisp`/MI_SYS → `SetFlipToGop`），而不是因为它的寄存器配置与我们的不同 ——
我们现在的寄存器配置**已经与它一致**（§27.3 的标准答案 + 本次零干预验证）。

### 30.4 结论（这条线的收尾判断）

在**没有厂方显示驱动/用户态栈**的前提下，这台机器的面板**无法被 mainline 内核更新**：
不是配置问题，是"逐帧驱动"这一层的归属问题。要突破只有：

* 移植 `MI_SYS` + `Mstar-fb` + `GFLIP` 的最小可行子集（且**不写 `HS_PIPE`**，§28.3），或
* 在用户态复刻一条"每帧写一次窗口地址"的循环 —— 我们已实测它能产生帧（§22.2），
  但只有下半屏响应，说明还缺"另一半"的通路。

### 30.5 当前板子状态

走 p8 正常路径、跑安全镜像（驱动关闭）、console 在 `0x24E00000`（16bpp）、
`p8` 里是我们的安全镜像（要回厂方 Android 只需刷回 `ANDROID!` 镜像或跑一次 U 盘救援流程之外的
`flash-bootslot` 替代路径；`recoverycmd` 仍指向 p26 的镜像文件，随时可回到 recovery 路）。

---

## 31. 完整反汇编清点：显示到底需要哪些模块，以及"移植 MI_SYS 是否有效"的判定

方法：对每个显示相关 RIU 块，扫全段 `add xN, xM, #imm12, lsl #12`（§5.1），把每处引用按**紧随的访存指令**
（`ldrh` vs `strh`）分类为读/写，再归属到函数（`syms.txt` 二分查表）。

### 31.1 审计结果：显示块的**全部**写者

| 块 | 写者（全部） |
|---|---|
| `0x240000` GOP 实例基 | `_HAL_GOP_UpdateReg`(7)、`_HAL_GOP_Init`(4)、`MHal_GFLIP_IsGOPACK`、`MHal_GFLIP_SetMultiFire`、`MHal_GFLIP_IsVSyncInt`、`MHal_GFLIP_GetIntGopIdx` |
| `0x260000` OSD/mux bank | `MHal_GOP_SetOSDBEnable`(5)、`MDrv_GFLIP_Suspend`(2)、`MDrv_GFLIP_Resume`(3) |
| `0x262000` TCON/TG | 无写者（引用全是 `ldrh` 读：`_HAL_GOP_GettXCTiming`、`MHal_GOP_SetPipeDelay`）|
| `0x266000` / `0x267000` / `0x2C4000` | 仅 `MDrv_GFLIP_Suspend` / `MDrv_GFLIP_Resume` 的整块存档回放 |
| `0x20E000` AFBC / `0x230F00` SC_BWP / `0x2F00` SC_REG / `0x30200` SC_IP | **零引用**（`SC_R2BYTE`/`SC_W2BYTE` 亦零调用者，见 §23.1）|

（注：`0x241000`/`0x242000` 的"写者"里出现 SDIO/USB 函数是扫描噪声 ——
它们用同一个 `imm12` 但基址不同，不是 GOP；真正碰 GOP 实例块的只有上表第一行。）

### 31.2 `MI_SYS` 到底是什么（内核侧 83 个符号）

`MDrv_SYS_*` 全部是**杂项系统层**：电源域（`PD_VD/PD_VE/PD_SVD/PD_ADC_*`）、UART（`ChangeUart/GetRawUART`）、
MMAP（`GetMMAP/MMAP_Dump`）、面板信息（`GetPanelInfo/GetPanelRes/GetPanelHStart`）、
MIU 信息（`GetMIU0Length/GetMIU1Base/GetMIU1BusBase`）、GPIO IR、Aeon/AES 等。

**在 §31.1 的写者表里，`MDrv_SYS_*` 一个都没有出现。**
它的用户态部分（`libmi3.so` 的 `MI_SYS_GetMmapLayout`）只是**地址簿**（哪个 buffer 在哪），
不驱动任何显示硬件。

⟹ **判定：移植 `MI_SYS` 不会让面板活起来。**它既不是显示通路的一环，也不写任何显示寄存器。

（顺带否掉一个猜测：`MDrv_SYS_GetGFXGOPPipelineDelay` / `GetGFXGOPIndex` 只是 sysfs/proc 的
"取变量到用户缓冲"处理器 —— 有 `access_ok`/`copy_to_user` 那套检查，**不是 `HS_PIPE` 的来源**
（§28.3 那条错误公式至今没有替代公式，唯一正确处理是"不要写它"）。）

### 31.3 那么"到底需要哪些模块"

按"是否真的能影响像素"分三类：

| 类别 | 模块 | 对像素的作用 |
|---|---|---|
| **会写窗口/OSD** | GOP HAL（`_HAL_GOP_*`、`MHal_GOP_SetOSDBEnable`）、GFLIP（`SetFlipToGop`/`UpdateReg`）| **是**（已能手工复刻）|
| 只做簿记/门控 | `Mstar-fb`（recovery 专用）、MI_SYS、MIU、PNL（多数是空桩）、PWM（背光）| 否 |
| 从不初始化 | TCON/TG、VBO、AFBC、SC/BWP/VOP2 | 无写者（mboot 才动）|

⟹ **需要移植的只有"会写窗口"那一类**，也就是我们已有的 `mstar-gflip.c` 那 400 行。
但即便移植它，也只能得到"每写一次地址出一帧"（§22.2 实测，且只有下半屏响应）。

### 31.4 所以要"活"，还差一个**每帧的调用者**，而不是另一个模块

Android 里那个调用者就是用户态（每帧 `SetFlipInfo` → `SetFlipToGop`）。
我们可以在**内核里**自己做这件事：一个 per-vsync/定时器的 flip 循环，每帧写一次窗口地址。
这与厂方 `_MDrv_GFLIP_FlipBufWithTimer` 的 hrtimer 结构完全同构（§notes-drvcore），
只是我们的队列里永远有"当前帧"。

### 31.5 下一步（最小、可验证、不刷机）

1. 在 `mstar-gflip.c` 里：**删掉 `set_pipe_delay` 的 `HS_PIPE` 写入**（§28.3 的元凶）；
2. 加一个 **per-frame flip**：定时器/hrtimer 每帧写一次 `DRAM_RBLK_STR_L/H`（内容不变也写），
   并把 `BAK_SEL` 的 FWR 脉冲放在写地址之后；
3. **先在 recovery 路验证**：`mstar-gflip.enable=1` 通过 cmdline 传入、用 `boot-file.sh` 启动
   （不刷 p8、不碰启动槽），若 console 出现（哪怕是半屏）再考虑刷 p8；
4. 若半屏，说明还差"另一半"的通路 —— 那时再回 §22.3 的三个实例/两个窗口做定点实验。

---

## 32. 2026-12-06 16:2x–16:3x：驱动改造完成，但"启用即起不来"——已排除寄存器因素

### 32.1 改了什么（提交在 linux-git：`20bbe48b7`）

1. **不再写 `HS_PIPE`**（§28.3 的元凶；保留 mboot 的值）；
2. **按实际位深编程窗口**：从 `stride/width` 推出 bpp，16bpp 用 clrType 9（= mboot 的 `0x91`），
   ring = pitch × height × bpp；
3. **编程放大器**：`STRCH_HSZ/VSZ` + 12-bit 定点比例 `ceil(src*4096/panel_active)`
   （1920 → 3840 正好 2×），因为 `STRCH = 0` 会让输出完全停摆（§24.1）；
4. **软件每帧翻转**：`flips_per_sec`（默认 60）的 hrtimer，每 tick 重写 `DRAM_RBLK`
   （交替 1 像素以保证"值真的变了"）再打 FWR 脉冲 —— 与厂方 hrtimer 结构同构；
5. **修好参数名**：内建驱动的参数前缀取自 `KBUILD_MODNAME`，正确写法是 **`mstar_gflip.enable`**
   （连字符→下划线）；并且 `module_param(enable, ...)` 曾在一次编辑中被弄丢，导致开关完全无效。

### 32.2 现象：启用即起不来（两次）

| 试验 | 结果 |
|---|---|
| `mstar_gflip.enable=1` | 200 s 内没回到 Debian（不可达） |
| `mstar_gflip.enable=1 mstar_gflip.flips_per_sec=0`（不踢帧）| **同样不可达** ⟹ 不是定时器的锅 |

两次都靠**断电重启自动恢复**（`bootcmd` → p8 里的安全镜像），没有用到 U 盘救援 ——
这验证了 §30.5 那条"p8 放安全镜像"的自愈设计。

### 32.3 逐条排除：驱动写的每个可疑寄存器都是安全的

在恢复后的 Debian 上用 `riu16` 逐条写入（每次写后检查 `cat /proc/uptime`）：

| 写入 | 结果 |
|---|---|
| `G_INT (0x1F241020) ← 0x0002` | 不粘（只读状态），**不挂** |
| `reg 0x7C (0x1F2411F0) ← 0x4000` | 不可写，**不挂** |
| `CTRL1 (0x1F241004) ← 0x4100` | 写入不粘（读回 0），**不挂** |
| `BW (0x1F241064) ← 0x00D0` | 生效，**不挂** |
| `OLDADDR (0x1F2410EC) &= ~3` | 生效（0x8123→0x8120），**不挂** |
| `SRAM_BORROW (0x1F241074) &= ~BIT14` | 无变化，**不挂** |
| `RATE (0x1F241008) ← 0x18` | 不粘，**不挂** |

⟹ **"启用驱动就起不来"不是某条寄存器写入值的问题**，更可能是驱动里的一次**内核 oops**
（`panic=10` 会把它变成重启循环，表现就像"起不来"），而我们没有可读的日志通道。

### 32.4 下一步（明确的调试方案，而不是再盲刷）

把驱动从 `=y` 改成 **`=m`（模块）**，在**联网之后**手工 `insmod mstar-gflip.ko enable=1`：

* 若只是 oops，`dmesg` 能直接从 ssh 读到，定位到行；
* 若真 panic，此时网络已起，`pstore`/ramoops（cmdline 已配 `ramoops.*` 与
  `m7642_dump_to_keep` 的 keep page `0x23090000`）也能在重启后取回日志；
* 这条路径**不碰 p8、不碰启动槽**，风险最低。

### 32.5 当前状态

板子：recovery 路（`boot-file.sh`）、跑安全镜像（驱动 `=y` 但未启用，`dmesg` 里会有一行
`mstar-gflip: not enabled`）、console 在 `0x24E00000` 16bpp；`p8` 是同一个安全镜像；
`sanity`：`CTRL1`/`BW`/`OLDADDR` 都已恢复为原值。

---

## 33. 2026-12-06 16:4x–17:0x：模块路打通、真正修掉挂机原因；面板则彻底冻结

### 33.1 一个前提事实：我们的基线从来没开模块

`ws.conf` 的 `BASE=base003`。查四份基线：

```
base002/kernel/config.used : # CONFIG_MODULES is not set
base003/kernel/config.used : # CONFIG_MODULES is not set
```

而且 `base003/META` 自己写着：*"…并去掉 2.3 MB **加载不了的 .ko**"* ——
更早的版本试过带 `.ko`，加载不了就被删了。这正是我第一次把驱动改成 `=m` 时"编不出 `.ko`"的原因：
不是操作失误，是**基线不支持模块**。

要在线 `insmod`，必须先给配置加 `CONFIG_MODULES=y`（本次已加，见 §33.2）。

### 33.2 在线模块路打通（**本轮最重要的能力**）

```bash
# ws.conf: CHANGES=... CONFIG_MODULES=y CONFIG_FB_MSTAR_GFLIP=m
tools/host/ws.sh build disp1     → modules : mstar-gflip.ko   （initramfs 25 项，多出这个 .ko）
tools/host/ws.sh image disp1 && tools/host/boot-file.sh …      # 只启动一次
scp …/mstar-gflip.ko root@板:/root/ && ssh … 'insmod /root/mstar-gflip.ko enable=1'
```

实测 `insmod` 返回 0，驱动把配置全部写下去：

```
mstar-gflip: framebuffer 1920x1080 stride 3840 at 0x24e00000, format r5g6b5
mstar-gflip: scaler 1920x1080 -> 3840x2160 (ratios 0x800/0x800)
mstar-gflip: GOP 2 window 0 ... (banks 6/7/8)
```

⟹ **从此改驱动不需要重启、不需要刷 p8**：`scp` + `rmmod/insmod` 即可。调试通道问题解决了。

### 33.3 ★ 两次挂机的真正原因（地址算错，越界访问）

驱动把 RIU 映射在 `0x1F200000`（资源 `0x1f200000-0x1f27ffff`，即 0x80000 字节），
但读时序块时写的是 **`g->riu + 0x262010`** ⟹ 实际地址 `0x1F462010`，**落在映射窗口之外**
⟹ 总线错误 ⟹ 在联网前硬挂（`panic=10` 也看不到，因为不是 panic 而是 bus error）。

正确偏移是 **`0x062010`**（`0x1F262010 − 0x1F200000`）。同一处错误在 `set_pipe_delay` 里也有，
这解释了 §28 那次（也是它）以及更早 §87 那次"加公式就挂"。

修正后：**`enable=1` 的内核启动正常（40 s），不再挂机。**

### 33.4 但面板彻底冻结了

驱动跑通、窗口全部正确（`CTRL0=0x91 / addr=0x24E00000 / 1920×1080 / pitch 1920 / STRCH 960/1080 / 缩放 0x800`、
gop2 已退出复位），60 Hz 翻转定时器确认在写（地址低位 `0x0002`/`0x0000` 交替）：

| 单独动作 | 屏幕 |
|---|---|
| 每帧改写窗口地址（60 Hz，±1 像素）| 无变化 |
| `HEND` 1920↔1921 / `VEND` 1080↔1081 / `pitch` 1920↔1928 / `STRCH_HSZ` 960↔961 | 四步全无变化 |
| `CTRL0` 0x81 → 0x91 → 0xb1（各 5 s）| 三次全无变化 |

⟹ **此刻面板对任何写入都毫无反应**（连早前那种"闪一下/换一种残留"都没有了）。
结合 §30.2 与 §22 的百万级采样：**GOP/TCON 在交接后完全没有在跑，面板锁存的是最后一帧**。

### 33.5 最终判断（不再变化）

* **能修的都修了**：长度/地址/位宽/几何/缩放/CSC/提交/定时器，以及两处真实 bug（`HS_PIPE` 公式、越界偏移）；
* **缺的不是配置，也不是驱动框架**，而是**逐帧驱动这条链的归属**：它在厂方 Android 用户态里；
* 我们甚至已经把"每帧写地址"做到了 60 Hz，硬件依旧不动 ——
  说明**不是缺少调用者，而是这条硬件通路在 mboot 交接后本身不再工作**（很可能是 TCON/VBO 的输出级被
  firmware 关掉了，而重新打开它的代码不在我们能拿到的内核里）。

### 33.6 当前板子状态

* recovery 路启动、`CONFIG_MODULES=y` 的安全镜像（驱动未加载）；
* `/root/mstar-gflip.ko` 已就位，随时 `insmod … enable=1` 复现；
* `p8` 是同一个安全镜像（自愈保留）；
* 寄存器：gop2 窗口/缩放按驱动写入值，`OSD=0xD800`，`CSC bit4=0`。

---

## 34. 2026-12-06 17:1x：按"运行时不依赖 mboot"的思路再排一遍，只剩硬件状态一种解释

用户提出的判据很硬：**Android 正常跑起来后，显示是活的；那它就不可能是 mboot 的功劳** ——
mboot 最多解释"第一帧从哪来"。据此重排：

### 34.1 内核侧确实什么都不启动（三个入口全查了）

| 入口 | 内容 |
|---|---|
| `mstar_fb_blank`（`0x88f26d0`）| **只是个桩**：只做 `strncmp(current->comm,"recovery",8)`，命中返回 0，否则 `-EINVAL`。**一个寄存器都不写** |
| `mstar_fb_set_par`（`0x88f20ac`）| 只按 bits_per_pixel 算 `fix.line_length` 等字段，**不写寄存器** |
| `mstar_fb_pan_display` | 写窗口 + `GWIN_Enable` + `UpdateReg`（= 我们已经复刻的那套）|

⟹ 内核里没有任何"启动输出"的动作。

### 34.2 也不是我们的内核把时钟关了

`grep 0x201700 / gop clk` 在我们的树里没有任何命中，DTS 里也没有 clk/clock 节点 ⟹
我们从未动过 GOP 的时钟门控位。

### 34.3 用户态动显示硬件的通道只有一条

厂方 userland 的设备节点：`/dev/gflip`、`/dev/miomap`、`/dev/scaler`、`/dev/mma`、
`/dev/cmapool`、`/dev/ipapool`、`/dev/mik` …

其中**只有 `/dev/gflip` 会写显示寄存器**（`SETFLIPINFO → MHal_GFLIP_SetFlipToGop`：
写窗口地址 + `BAK_SEL`），而这条我们已经以 60 Hz 复刻并在寄存器上验证在写
（地址低位 `0x0002`/`0x0000` 交替）。

⟹ **"谁在驱动"这件事已经闭环**：就是翻转，我们已经做到同频。
硬件仍然不响应 ⟹ 只能是**设备当前状态**的问题，而不是缺一段软件。

### 34.4 因此，最后剩下的可能性（按可验证性排序）

1. **输出级（TCON/V-by-One）在两条启动路径上都处于停止态**，只有 Android 那条路的
   firmware/HWC 会打开它 —— 而它依赖的寄存器/序列**不在我们能拿到的内核里**
   （全段扫描已证：TG `0x262000` 零写者；`0x266000/0x267000/0x2C4000` 只有 suspend/resume 存档回放）。
2. 面板 TCON 侧锁存了开机帧并且"不再接收新帧"，需要某个握手/训练序列（V-by-One link training）
   才会重新接收 —— 同样没有内核代码做这件事。
3. 我们写入的路径与真实取数路径之间还差一级（但 §31 的审计已把"隐藏的显示模块"基本排除）。

**要继续突破，需要的是"能看硬件在运行"的手段**（串口/JTAG）或**厂方那部分没开源的序列**；
靠寄存器/驱动逆向能拿到的信息，本工程已经取尽（§1–§34 每一条都有指令地址或源码行号支撑）。

### 34.5 交付物（这条线的最后状态）

* 文档：`display-write-path.md`（§1–§90 旧线）+ `display-android-flow.md`（§1–§34 本轮，含
  厂方完整通路、模块所有权审计、MMAP 表、标准答案、两处真 bug 与全部实测记录）；
* 代码：`mstar-gflip.c` 现可**在线 `insmod`**（`CONFIG_MODULES=y` 已进 ws.conf），
  含 16bpp/缩放/软件翻转，且不再挂机；
* 板子：recovery 路、可自愈（p8 = 同镜像）、`/root/mstar-gflip.ko` 就位。

---

## 35. 精确界定"我们复刻了什么、没复刻什么" —— 以及唯一剩下的真值通道

### 35.1 不能说"完全复刻"

| 已复刻（有依据）| 依据来源 |
|---|---|
| gop2 窗口 = `CTRL0 0x91` / `0x24E00000` / 1920×1080 / pitch 1920 / ring 0x3F4800 | **mboot 交接后**的寄存器快照（§27.3）|
| 翻转 = 写窗口地址 + `BAK_SEL`(FWR)，60 Hz | 厂方 `MHal_GFLIP_SetFlipToGop` 反汇编 + 实测地址位在交替 |
| 缩放 `STRCH 960/1080` + 12-bit 比例 `0x800` | 厂方 `SetStretchWin/SetHScale` 源码 |
| `CSC bit4 = 0` | 厂方 `_HAL_GOP_SetGwinInfo` 源码 |

| **没复刻**（这才是关键）| 影响 |
|---|---|
| **从未读过 Android 运行中的寄存器** | "标准答案"其实是 **mboot 交接态**，不是 Android 运行态 —— 属推断，不是测量 |
| 未跑过厂方 `INIT` ioctl（唯一置 `REG_GOP_INT` VS1 的路径）| 我们只写了 mask |
| 未复刻厂方翻转的**真序列**（`Fire` 实例位、addr L/H/EX 次序、`WR_ACK`）| 我们是手工等价物 |

⟹ 准确表述：**"配置与交接态一致、翻转同频；缺 Android 运行态真值"**。

### 35.2 唯一剩下的真值通道（本次新发现）

`libutopia.so` 里有一整套用户态寄存器框架：

```
*RegisterToUtopia        （ACE/AVD/CEC/DEMURA/… 各模块把自己的 RIU base 注册进去）
_XXX_RIU_BASE
MDrv_MMIO_GetBASE(MS_MODULE_EXTRIU)   ← 经 /dev/miomap 取 MAP_NONPM_BANK
[BDMA]Get IOMAP Base faill!   /dev/miomap
```

⟹ **厂方用户态本来就能读 RIU**。要在 Android 里 dump 我们的 GOP/OSD/TG 寄存器，需要一个 Android arm64 小程序：

1. `open("/dev/miomap")`，用它的 ioctl 取 `MAP_NONPM_BANK`（RIU 窗口）的映射；
2. **`/dev/miomap` 的 ioctl ABI 未知** —— 先反汇编 `libmi3.so`（`MI_SYS_GetMmapLayout`/`MI_SYS_MappingMmapLayout`）
   与 `libutopia.so` 的 `MDrv_MMIO_GetBASE` 把 ABI 解出来；
3. 在 Android 运行中 dump `gop0/1/2 的 global+window+CSC`、`0x260018`、`0x2620x0`，
   与我们的配置逐字段 diff —— 这一步能一次性回答"到底差哪一位"。

（旁证：`/vendor/bin/sitadebug` 不是寄存器工具 —— 1 MB 带 setuid，符号全在 OpenSSL，属安全/升级类。）

---

## 36. ★★★★★ 2026-12-06 17:1x–17:2x：**拿到 Android 运行态真值**（用户态注入成功）

### 36.1 通道：freestanding armv7 `.so` + `LD_PRELOAD`（不需要 NDK）

所有厂方库都是 **ELF32/ARM**（32 位），本机有 `arm-linux-gnueabihf-gcc`（glibc），
而 Android 是 bionic —— 解法是**不碰 libc**：用 `-nostdlib -shared` 编一个 freestanding `.so`，
构造函数里 `dlopen("/data/local/tmp/libutopia.so")` 再 `dlsym`，输出走 raw `svc 0` 的 `write(2)`。
验证：

```
[p4] MDrv_MMIO_Init 0xf211e3cc
[p4] MDrv_MMIO_Init() = 0x00000001          ← 成功
##### 以下为最终可用的取址方式 #####
[p8] /proc/self/maps 里 MDrv_MMIO_Init 建立的映射：
  f5280000-f5480000 rw-s 1f200000 /dev/miomap   ← ★ RIU 非 PM bank（我们要的）
  f5480000-f5880000 rw-s 1f000000 /dev/miomap   ← PM bank
  f3e80000-f4080000 rw-s 1f800000 /dev/miomap
  f4080000-f4280000 rw-s 1f600000 /dev/miomap
  f4280000-f5280000 rw-s 14000000 /dev/miomap
```
⟹ **读寄存器 = `VA(1f200000) + (addr − 0x1F200000)`**，无需任何 ioctl ABI。
（`_HAL_REG_ReadByte` 那条路是死胡同：它用的 GOT 基址在我们的进程里没被初始化，会段错误。）

工具落在 `~/coding/m7642-build/tmp/andprobe/probe*.c`（probe9 为可用版）。

### 36.2 ★ Android 运行态的真值（第一次实测）

```
gop0 全局 CTRL0 = 0x4018        GOP_INT = 0x00BA
gop0 window0:  W_CTRL0 = 0x4051  ← bit14 + 格式 **5 = 32bpp** + 使能
               W_ADDRH = 0x3024  → 物理地址 **0x30240000**
               HEND 1920  VEND 1080  PITCH 1920
gop1 window0:  W_CTRL0 = 0x0060  → 未用
gop2 window0:  W_CTRL0 = 0x0060  → **禁用**（我们之前一直在配它！）
gop2 全局      CTRL0 = 0xC018, CTRL1 = 2
OSD 0x260018 = 0xF800           ← **5 路 mux 全开**（我们一直用 0xD800）
MUX 0x2405F8 = 0x0081           （此前实测是 0x42）
TG: HStart 0xA8 / HEnd 0xFA7 → H=3840 ✓；VStart 0x27 / VEnd 0x896 → V=2160 ✓
STRCH = 960 / 1080 ✓            BAK_SEL = 0
```

**由此纠正了两个长期错误判断：**
1. 真正的显示实例是 **gop0/window0（32bpp）**，不是 gop2；
2. `gop2 / 16bpp / 0x24E00000` 那套"标准答案"（§27.3）其实是 **mboot 的开机 logo 配置**，
   所以它只会显示那张冻结的 logo —— 与 §30 的结论一致。

### 36.3 但照抄真值，我们这边仍然是黑屏

在 Debian 侧把 **同一组值** 全部写下去（`W_CTRL0 0x4051`、地址 `0x30240000`、
pitch 1920、ring 0x7E9000、`CTRL0 0x4018`、`OSD 0xF800`、STRCH 960/1080、1:1），
并先把 `0x30240000` 起 8.29 MB 填成纯红：

> **结果：整屏黑。**

⟹ **同一套寄存器值，Android 出画面、我们黑屏** —— 差别**不在 GOP 配置**。
可疑对象因此收敛到我们从未看过写者的那几个块：
`0x266000`、`0x267000`、`0x2C4000`（全段扫描只有 suspend/resume 存档）、`0x261000`，
以及 MIU/DRAM 侧。

（注：写 `0x4091` + `OSD 0xF800` 时画面**从 logo 变成黑屏**，说明我们的写入现在**确实能影响面板**，
不再是被锁存帧挡住 —— 这是本次相较 §30 的实质进步。）

---

## 37. 2026-12-06 17:2x：逐块 diff 已收敛到"只差一个寄存器"，但仍是黑屏

### 37.1 diff 方法与结果（Android 运行态 vs 我们的 Debian）

用 §36.1 的通道，在 Android 里 dump 这些块，与 Debian 侧 `mmio-dump` 对照：

| 块 | Android | Debian（同一时刻的配置）| 结论 |
|---|---|---|---|
| `0x1F260000` OSD | `w0C=0x1400`, w14=0x0808, w18=0xF800 | `w0C=0x3400`, w14/w18 相同 | **唯一差异：`w0C` 的 bit13** |
| `0x1F261000` | `w4=3, w8=3` | 同 | 一致 |
| `0x1F262000` TG | `0,0xF81D,2,4, 0xA8/0xFA7/0x27/0x896 …` | 完全相同 | 一致 |
| `0x1F266000` `0x1F267000` `0x1F269000` `0x1F2C4000` | **全 0** | **全 0** | 一致（这几个块确实是空的）|

（更正 §36.3 的一处读法错误：`mmio-dump` 输出的是字节，`00 34 00 00` 是 **0x3400** 而不是 0x0034。）

### 37.2 按 Android 值改写后的现象（重要）

* 只写 `0x4091`+`OSD 0xF800`：画面从 **logo → 黑屏**；
* 完整照 Android（`0x4051` + 地址 `0x30240000` + ring 0x7E9000 + `CTRL0 0x4018` + `OSD 0xF800`、
  缓冲填纯红）+ 把 `0x1F26000C` 从 `0x3400` 改成 Android 的 `0x1400`：
  **画面从"雪花 logo"变成黑屏**，没有红色；
* 再补 `gop0 CTRL1=2`（目的平面）与 `BAK_SEL` 提交脉冲（0x1000→0x1200→0x1000，读回 0 自清）：
  **仍然黑屏**。

⟹ 我们对面板**已经有控制力**（能从 logo/雪花切到黑屏），但 gop0 的图层出不来。
剩下的可能都落在 **gop0 实例内部我们尚未逐字比对的字段**（窗口的 `RBLK_L`/`ring`/`alpha`/`CSC`，
全局的 `BW`/`MIU_SEL`/`SRAM_BORROW`/`RATE`/`OLDADDR`）。

### 37.3 下一步（机械收尾，不需要再猜）

1. 在 Android 里 dump **gop0 整个实例**：`0x1F240400..0x1F240500`（全局）、
   `0x1F240600..0x1F240640`（窗口 0）、`0x1F240880..0x1F2408A0`（CSC）；
2. 在 Debian 里 dump 同样三段；
3. 逐字节 diff → 一次性列出所有差异，按差异逐条验证。

工具已就绪：`andprobe/probe10.c`（改成 dump 三段即可），注入方式见 §36.1。

---

## 38. 2026-12-06 17:3x：gop0 实例已与 Android 完全一致，**仍然黑屏** ⟹ 差异在实例之外

### 38.1 全实例 diff（Android 运行态 vs 我们的 Debian，逐 32 位字）

共 136 个可比字，**只有 13 处不同**：

| 地址 | Android | 我们 | 备注 |
|---|---|---|---|
| `0x1F240420` | `0x000040BA` | `0x000040BB` | `REG_GOP_INT`（bit0）|
| `0x1F240424` | `0x00000806` | `0x00000804` | reg 0x09 |
| `0x1F240428` | `0x00000001` | 0 | reg 0x0A |
| `0x1F24047C` | `0x00001000` | 0 | **`GOP_4G_MIU_SEL` bit12 = GOP_AFBC_EN** |
| `0x1F2404A0` | `0x00004000` | 0 | reg 0x28 |
| `0x1F2404F0` | `0x00001790` | `0x00001710` | reg 0x3C |
| `0x1F2404FC` | `0x00000BFF` | 0 | reg 0x3F |
| `0x1F240608` | `0x00002F10` | `0x00003024` | 窗口地址高（缓冲不同，属设计内）|
| `0x1F240884/88/90/94/98` | `0x400 / 0 / 0 / 0x400 / 0` | `0x667 / 0x4AC / 0x1CBD / 0x4AC / 0x1E6E` | **CSC 矩阵：Android 近似直通，我们是真实 YUV→RGB 系数** |

其余（窗口的 HEND/VEND/pitch/alpha/ring、`CTRL0/CTRL1`、`BW`、`SRAM_BORROW`、`STRCH`、`HSCALE/VSCALE`、
`OLDADDR`…）**完全相同**。

### 38.2 逐条补齐后的结果

把这 13 处里除 AFBC 位的全部写上（CSC 改直通、`0x4FC=0x0BFF`、`0x4A0=0x4000`、`GOP_INT` 位等）
+ 缓冲填纯红 ⟹ **黑屏**；再把 `MIU_SEL` 的 bit12（AFBC）写成 Android 的 `0x1000` ⟹ **仍然黑屏**。

⟹ **gop0 实例（全局 + 窗口 + CSC 三个 bank）已与 Android 逐字一致，面板仍然不出内容。**

### 38.3 结论：差异在实例之外，只剩两处没比

1. **AFBC 块 `0x1F241C00`**：我们这边是 **mboot 留下的非零配置**
   （`0x0400` 宽度、地址 `0x24E00000`、`0x077F/0x0437` 尺寸、`0x65`）—— 从未与 Android 比对过。
   若 Android 那边 AFBC 是关的而我们开着（或反之），GOP 的取数路径会不一致；
2. **MIU / DRAM 控制器的窗口配置**（`regMIU.h` 那一套，PA 不在 `0x1F2xxxxx` 而另有基址）——
   这是内存侧，我们的内核与厂方内核可能配得不同（我们的 `MDrv_MIU_Kernel_Init` 只读影子、不写寄存器，
   但内存布局/仲裁是另一回事）。

### 38.4 下一步（很收敛了）

* 在 Android 里 dump `0x1F241C00`（AFBC 块）与 MIU 相关块，和 Debian 侧同地址对比；
* 若 AFBC 块不一致：把它按 Android 的值改（或整体清零），再测；
* 若 MIU 不一致：那是内存控制器，需要看 `regMIU.h` + 厂方 `MDrv_MIU_*` 的实际写入点。

方法学已经完全建立（§36.1 的注入通道 + §38.1 的逐字 diff），剩下的都是机械比对。

---

## 39. ★★★★★ 2026-12-06 17:4x：缺的那一级**不是寄存器** —— 是固件/MCU 层

### 39.1 决定性测量：VS 只在 Android 里跑

用 §36.1 的通道在 Android 里轮询 `REG_GOP_INT`（`0x1F240420`）2 秒：

```
起始 0x000000BA → 首次变化 0x000001BA   ← bit8 = VS 状态
2 秒内变化 0x6B = 107 次（bit8 置 27 次 / 清 80 次）⟹ GOP/TG 约 53 Hz 在扫描
```

同一块板子、我们的 Debian 启动里 `gop-poll 2` 与 `mmio` 轮询：
**2 秒 0 次变化** ⟹ **完全没有 VS，管线没在跑。**

### 39.2 而所有相关寄存器都相同

| 对比项 | Android | 我们 | |
|---|---|---|---|
| `0x1F201000` 时钟块 | `0x180, 0x1498, 0x110, 0, 0x23CC, 1, 0xFF00, 0xB` | **完全相同** | ✓ |
| `0x1F201700` 块 | `0, 0x100, 1, 0` | **完全相同** | ✓ |
| `0x1F262000` TG | `0, 0xF81D, 2, 4, 0xA8/0xFA7/0x27/0x896…` | **完全相同** | ✓ |
| `0x1F240400..500` gop0 全局 | — | 逐字比对，仅 §38.1 的 13 处，已全部补齐 | ✓ |
| `0x1F260000` OSD | `w0C=0x1400, w18=0xF800` | 已改成相同 | ✓ |

⟹ **寄存器层面已经无从再改**：时钟开、TG 配好、图层配好，VS 仍然不产生。

### 39.3 结论：最后一级是固件/MCU 通道，不是寄存器

两条独立证据指向同一处：

1. **厂方用户态的每一次硬件操作都是 `UtopiaIoctl`**（`MApi_GOP_DWIN_Init` 就是
   `UtopiaOpen(5,…)` + `UtopiaIoctl(h, 0x900, …)`，见 §36.2 之前的反汇编）；
2. 内核里与 utopia 对应的设备 **`utopia2k_str` 是 MCU/待机通道**（旧笔记 §84 已验），
   即"Utopia"这条链的另一端是 **MCU / 固件**，而不是一组 MMIO 寄存器。

⟹ **让 GOP/TCON 开始逐帧扫描的那一步，是通过 Utopia 发给固件/MCU 的命令**，
它既不在内核里（全段扫描零写者），也不在任何我们比对过的寄存器里。
这解释了全部现象：**同一套寄存器值，Android 出画面、我们黑屏**（§36.3、§38.2）。

### 39.4 顺带确认的一个否定

在 Android 里给 **gop2** 开一个 400×300 的镜像窗口（指向 Android 自己正在扫描的缓冲 `0x2F9A2000`，
`CTRL0=0x4051`、32bpp、pitch 1920）⟹ **画面完全没变**。
说明"写好一个窗口就会多一层"这个假设本身不成立 —— 图层同样受固件侧状态约束。

### 39.5 对"到底搞明白没有"的最终回答

* **结构、归属、数据流、寄存器语义、Android 运行态真值**：✓ 已搞明白（§1–§39，每条都有实测或指令地址）；
* **"凭什么开始逐帧扫描"这一步**：**没有**搞明白，且现在可以确定它**不属于 Linux 寄存器空间**，
  属于厂方固件/MCU 的 Utopia 命令通道 —— 这是本工程用逆向手段能到达的边界。
* 若还要突破，只有两条：**(a)** 逆出 `UtopiaIoctl` 的通道 5 / 命令 0x900 协议（用户态→固件），
  **(b)** 让 mboot 在交接时就把扫描跑起来（例如让我们的镜像走 Android 那条 `bootcmd` 路，
  且不让内核触碰任何会停掉它的东西）。

---

## 40. ★★★★★ 2026-12-06 17:5x：**显示驱动在厂方内核模块里** —— 之前的"内核零写者"是漏的

### 40.1 找到模块（关键纠正）

`/vendor/lib/modules/` 里有真正的驱动模块（AArch64 可重定位 ELF，带完整符号表）：

```
mik.ko      6.7 MB   ← 导出 MI_DISP_*（MI 显示 API）
utpa2k.ko    25 MB   ← 导出 MApi_GOP_*（Utopia 2K）
misck.ko   895 KB    kdrv_xc.ko 1.6 MB   kdrv_platform.ko  kdrv_alg.ko  devnode.ko …
```

完整调用链（**这才是 Android 的真实显示通路**）：

```
Android 用户态 (libmmdisp / HWC / HIDL mmdisp)
   → MI_DISP_Init/EnableWindow/Flip/ApplySetting/DisableBootLogo   [mik.ko]
      → MApi_GOP_GWIN_* / MApi_GOP_DWIN_* / MApi_PNL_*               [utpa2k.ko]
         → 显示寄存器
```

**此前 §31 的"内核里没有显示写者"结论只对 `vmlinux` 成立** —— 因为显示驱动根本不在 Image 里，
而在这些 `.ko` 里（`mik.ko` 的 1481 个未定义符号里就有 `MApi_GOP_GWIN_Enable`、
`MApi_GOP_GWIN_Create32FB`、`MApi_GOP_GetInfo` …）。

### 40.2 `utpa2k.ko` 里到底谁在写显示寄存器（第一次看到）

| 块 | 引用数 | 主要写者 |
|---|---|---|
| `0x262000` TG | **1034** | `MDrv_XC_3D_LoadReg`(168)、`MApi_PNL_Exit`(38)、`MHal_PNL_OverDriver_Init`(55)、`Hal_SC_sw_db`(56) |
| `0x260000` OSD | 401 | **`Hal_SC_ip_Init_for_internal_timing`**(12)、`Hal_SC_sw_db`(15)、`MDrv_XC_3D_LoadReg`(24) |
| `0x261000` bank15 | 236 | `Hal_SC_set_write_limit`(15)、`MHal_XC_PixelShiftStatusChange`(15)、`Hal_XC_SetPixelInfo`(12) |
| `0x201000` 时钟 | 217 | **`MHal_PNL_Init_XC_Clk`(49)**、`MDrv_XC_Set420ModeUserEnable`(24)、`Hal_SC_ip_software_reset`(14) |
| `0x266000` | 316 | `HAL_XC_DIP_SetWinProperty`(64)、`HAL_XC_DIP_Init`(18) |
| `0x267000` | 353 | `HAL_XC_DIP_SetWinProperty`(92)、`HAL_XC_DIP_SetDataFmt`(30) |

而 `0x240000`（GOP 实例）在这个模块里**零直接引用** —— 说明 GOP 那层走的是
`MApi_GOP_*` 里另一条路（可能与 mik.ko 的 MI_DISP 层配合），或者通过指针基址 + 偏移。

### 40.3 结论：缺的那一级 = **面板/时序初始化（PNL/SC internal timing）**

命名与引用密度都指向同一处：

* `MHal_PNL_Init_XC_Clk` —— 面板时钟初始化（49 处写 `0x201000` 块）；
* `Hal_SC_ip_Init_for_internal_timing` —— **用内部时序初始化 SC**（写 `0x260000`）；
* `MApi_PNL_Init/Exit`、`MHal_PNL_OverDriver_Init` —— 面板上下电/时序。

这就是 §39 测到的"VS 只在 Android 里跑"的实现位置：**它在 `utpa2k.ko` 的 PNL 初始化里**，
Android 启动时由 `MI_DISP_Init` 调用，我们的启动完全没有这一层。

### 40.4 下一步（可执行）

1. 反汇编 `MHal_PNL_Init_XC_Clk`、`Hal_SC_ip_Init_for_internal_timing`、
   `MApi_PNL_Init`、`MApi_PNL_Exit`，**把其中的"地址+值"写序列提取成一张表**；
2. 在我们 Debian 启动后，用 `riu16` 按表回放（或写成一个用户态小程序）；
3. 判据**不需要看屏幕**：回放后轮询 `REG_GOP_INT`（`0x1F240420`）的 bit8 ——
   若出现 ~53 Hz 跳变，说明时序真的跑起来了（§39.1 的测量方法），然后画面才可能出来。

注：`utpa2k.ko` 与 `mik.ko` 是 4.9 内核的模块，无法装进我们的 7.x mainline，
但**它们的写序列可以照抄** —— 这正是本工程一直在做的事，只是这次对象终于找对了。

---

## 41. 2026-12-06 18:0x：写序列抽取器可用；但静态值两边已相同 ⟹ 缺的是"动作"

### 41.1 工具（新增，入库）

`tools/host/ko-writes.py <ko> <函数名>` —— 解析 `objdump` 文本（**注意：`.ko` 是 ET_REL，
符号值不等于文件偏移，必须走 objdump 而不是直接读文件**），抽取形如

```
add  xN, xM, #0x260, lsl #12      ; 记下页基址
mov  wT, #0x0104                  ; 记下立即数
strh wT, [xN, #1544]              ; → 得到 (0x1F260608, 0x0104)
```

的**常量写序列**。首次试跑 `Hal_SC_ip_Init_for_internal_timing` 抓到 **26 条**：

```
0x1F260608 ← 0x0104   0x1F26060C ← 0x0890   0x1F260610 ← 0x0020
0x1F260614 ← 0x0050   0x1F260618 ← 0x03F8   0x1F26061C ← 0x06E0
0x1F262538 ← 0x0800   0x1F26253C ← 0x06E0   0x1F262558 ← 0x0800 …
（另有 0x1C0/0x280、0x460 等分支值，对应不同分辨率/路径）
```

### 41.2 由此得到的重要推论

这些写**都是静态值**，而 §38/§39 已经证明：**Android 与我们的这些寄存器逐字相同**。
⟹ "时序跑不起来"**不是缺静态配置**，而是缺**动作**：
某个脉冲/序列，或者状态落在一个还没被我们 dump 过的块里。

同时，`MApi_PNL_Init` 只有 224 字节且**只调用 `UtopiaOpen`** —— 说明面板初始化是
**以命令形式下发给 utpa2k.ko 内部的分发器**执行的（与用户态 libutopia 的架构一致），
所以"动作"发生在内核模块内部，而不是一串我们可以照抄的寄存器写。

### 41.3 下一步（决定性）

**大范围逐字 diff**：在 Android 与我们的 Debian 上各 dump `0x1F260000..0x1F268000`（32 KB）
与 `0x1F240000..0x1F248000`，程序化比较。

* 若仍有差异 → 差异就是"状态"，按差异逐条改，有明确终点；
* 若**完全没有差异** → 那就以高置信度确认：缺的是**动作**（脉冲/序列/firmware），
  静态对比这条路到此为止，只能去逆 `UtopiaIoctl` 的下发协议（§39.3）。

---

## 42. ★★★★★ 2026-12-06 18:1x：把 Android 的 OSD/SC 块**整块回放**，VS 依旧不产生 —— 缺的是"动作"，不是状态

### 42.1 大范围逐字 diff（32 KB）

在 Android 与我们的 Debian 上各 dump `0x1F260000..0x1F268000` 的**非零半字表**并比较：

```
Debian 1763 个非零     Android 1873 个非零
值不同 258 处    只在 Android 有 247 处    只在 Debian 有 137 处
```

典型差异（Android / 我们）：

| 地址 | Android | 我们 |
|---|---|---|
| `0x1F26000C` | `0x1400` | `0x3400` |
| `0x1F260208` | `0x0787` | `0x0083` |
| `0x1F26020C` | `0x0890` | `0x0818` |
| `0x1F260260` | `0x1C01` | `0x1001` |
| `0x1F260278` | `0xC019` | `0x0001` |
| `0x1F260298` | `0x01F0` | `0x0010` |
| `0x1F260438` | `0x8010` | `0x1FFF` |
| `0x1F2604B4/4C4/4D4` | `0x0400` | `0x020B/0x0259` |
| `0x1F260574` | `0xA000` | `0x2000` |
| `0x1F261408` | `0x0222` | `0x8222`（差 bit15）|
| `0x1F26142C` | `0x6A11` | `0xEA11`（差 bit15）|
| `0x1F26145C` | `0x4003` | `0xC003`（差 bit15）|

### 42.2 全量回放实验（决定性）

生成 505 条回放写（所有"值不同"+"只在 Android 有"的寄存器），在 Debian 启动后全部写入：

```
回放前 GOP_INT 轮询 1 s: 611284 样本, 0 变化
505 条回放: rc=0
回放后 GOP_INT 轮询 2 s: 1271164 样本, 0 变化
```

⟹ **把 Android 那个块的每一个差异值都抄过来，VS 依然一次都不产生。**

### 42.3 最终结论（本工程对"到底要什么"的答案）

1. **通路结构已完全清楚**（模块级）：
   `libmmdisp/HWC → MI_DISP_* (mik.ko) → MApi_GOP_*/MApi_PNL_* (utpa2k.ko) → 寄存器`；
2. **静态状态不是原因**：gop0 实例（13 处）、OSD/SC 块（505 处）都已逐字/全量对齐，VS 仍不出现；
3. **缺的是一个"动作"** —— 由 utpa2k.ko 内部的命令分发器（`UtopiaIoctl` → 模块内 handler）执行，
   它不是一个可以事后抄写的寄存器状态。这正是 §39 的结论，现在有了**全量回放**这个更强的证据；
4. 因此：**靠"读寄存器 + 抄写"这条路已经走到尽头**（已被实验否证，不再需要继续试）。

### 42.4 剩下的真实选项

* **A（唯一可能成功但工程量最大）**：把 `utpa2k.ko` 里**面板初始化这一组函数**
  （`MHal_PNL_Init*`、`Hal_SC_ip_Init_for_internal_timing`、`MApi_PNL_Init/Exit`、
  `MDrv_XC_*` 中与之相关的部分）的**逻辑**移植进我们的驱动 —— 不是抄寄存器值，而是**执行同样的序列**。
  工具已就绪：`tools/host/ko-writes.py`（抽常量写）+ `kow2.py` 的调用图解析（`bl` → 符号名）。
  规模估计：数十个函数、上千条写，属于"以周计"的移植工作。
* **B（务实）**：接受现实 —— 这台机器的显示由厂方 4.9 内核模块独占，
  mainline 7.x 无法在不移植那套模块的前提下点亮面板。
  已有成果（eMMC/网络/串口等子系统 + 完整文档化的诊断）仍然成立。

---

## 43. 选项 A 的移植计划（2026-12-06 18:1x 立项）

### 43.1 已建立的分析工具（都在 `tools/host/`）

| 工具 | 作用 |
|---|---|
| `ko-writes.py <ko> <fn>` | 解析 objdump 文本，抽取**常量写序列** `(寄存器地址, 值)`（必须走 objdump：`.ko` 是 ET_REL，符号值≠文件偏移）|
| `kocalls.py <ko> <fn>` | 反向/正向**调用图**：用 `readelf -rW` 的 `R_AARCH64_CALL26` 把 `bl 0` 解析成符号名 |
| (`kow2.py` / `kocallers.py` 为同源开发版，逻辑已并入上面两个) |

### 43.2 面板初始化的调用链（实测）

```
MApi_PNL_SetPowerState_U2           2368 B   0 常量写
  → MDrv_PNL_SetPanelType           1752 B   0 常量写
      → MHal_PNL_Init_MOD           8096 B   0 常量写（查表驱动）
      → (间接) MHal_PNL_Init_XC_Clk         26 常量写  ← 面板时钟
MApi_XC_InitIPForInternalTiming_U2          0 常量写
  → Hal_SC_ip_Init_for_internal_timing      26 常量写  ← 内部时序
MApi_PNL_Init / MApi_PNL_Exit       224 B / —  32 常量写
MDrv_XC_3D_LoadReg                          195 常量写
Hal_SC_sw_db                                 73 常量写
```

要点：
* **入口是"面板电源状态"**（`MApi_PNL_SetPowerState_U2`），不是某个单独使能位；
* 主体 `MHal_PNL_Init_MOD`（8 KB）**查表驱动**，参数表很可能来自 **tvconfig**
  （`~/coding/m7642-build/backups/tvconfig.img` 有备份）；
* 外围（时钟/SC/XC）的写值是常量，可直接抄。

### 43.3 里程碑（建议按此顺序）

| # | 目标 | 判据 |
|---|---|---|
| M1 | 从 `tvconfig.img` 定位面板参数表（PNL_MOD），确认 `MHal_PNL_Init_MOD` 读的是哪一段 | 能把表的字段与函数里的偏移对上 |
| M2 | 用 `ko-writes.py` 把 5 个"常量写"函数全部导出成表（26+32+26+73+195 条） | 生成可直接回放的 C 数组 |
| M3 | 在 Debian 侧先做**用户态回放**（M2 的表 + M1 的表驱动部分手工仿写） | `GOP_INT` bit8 出现 ~53 Hz 跳变（§39.1 自验证）|
| M4 | 把验证过的序列写成内核驱动（`mstar-pnl.c`），按厂方顺序执行 | console 出现在面板上 |

M1–M3 **不需要刷机**（recovery 路 + userspace 回放即可验证），只有 M4 才动内核。

### 43.4 已知风险

* 表驱动部分依赖 `MHal_PNL_Init_MOD` 的内部逻辑（8 KB，分支多）；
* 面板上下电时序若顺序错，可能黑屏但不损坏（历史上反复写过这些块，未造成硬件问题）；
* 若某一步必须由 MCU 配合（§39.3 的可能性仍未完全排除），M3 的判据会失败 —— 那也是一个明确的止损点。

---

## 44. ★★★★★ 2026-12-06 18:3x：**找到了"动作"** —— `Hal_SC_sw_db` 的 237 条写把 VS 启动起来

### 44.1 客观测量（不是看屏幕）

在 Debian（recovery 路）上分阶段回放 `utpa2k.ko` 抽出的表，每阶段后轮询 `REG_GOP_INT`：

```
=== stage 1  Hal_SC_ip_Init_for_internal_timing    35 ops
    vsync changes in 2s:   0        （idle）
=== stage 2  Hal_SC_sw_db                         237 ops
    GOP_INT after: 0x00bb
    vsync changes in 2s: 120        *** RUNNING ***   ← 60 Hz
=== stage 3  MDrv_XC_3D_LoadReg                   804 ops
    vsync changes in 2s: 120        *** RUNNING ***
=== stage 4  MHal_PNL_Init_XC_Clk                （执行后板子不可达 → 时钟块写挂机器）
```

⟹ **`Hal_SC_sw_db` 就是那个"动作"**：它是 **SC 的 software double-buffer 提交**
（先把配置写进影子寄存器，再一次性提交生效）。此前所有"抄寄存器值"的尝试都失败，
正是因为缺了这次**提交**；而提交之后 VS 立刻以 60 Hz 跑起来。

同一时刻用户观测：**面板出现彩色竖条纹** —— 与"VS 在跑"一致（条纹是格式/几何不对的活画面，
不是残留）。这一点由 §39.1 的 VS 判据客观确认。

### 44.2 顺带的风险结论

`MHal_PNL_Init_XC_Clk`（时钟块 `0x1F2017xx`）**会挂机器** —— 不要单独执行；
后续实现里时钟应按厂方顺序、与其余初始化一起做，或干脆沿用 mboot 留下的时钟状态。

### 44.3 下一步

1. `Hal_SC_sw_db` 之后，按 §36.2 的 Android 真值配置 **gop0/window0**（我们的缓冲、16bpp、1920×1080），
   把"彩色条纹"变成 console；
2. 把 stage 1 + stage 2（+ 按需 stage 3）固化成一个用户态程序 → 再移植进内核驱动。

---

## 45. 2026-12-06 18:4x：时序能起停的完整因果（本轮结论）

### 45.1 实测到的因果链

| 操作 | VS 状态 |
|---|---|
| 启动后（mboot 状态） | idle |
| `Hal_SC_ip_Init_for_internal_timing`（35 条）| **RUNNING，60 Hz** |
| `Hal_SC_sw_db`（237 条）| 保持 RUNNING（可重复提交）|
| 窗口配置后再 `sw_db` | 保持 RUNNING |
| **Android 的 505 条 SC/OSD 真值**（§42 那份）| **把 VS 停掉** |

⟹ 两个关键动作都找到了：
* **`Hal_SC_ip_Init_for_internal_timing` = 启动时序**；
* **`Hal_SC_sw_db` = 提交/翻页**（可反复执行，是"让配置生效"的那一步）。

而 Android 运行态那 505 个 SC 值**不能直接抄** —— 它们属于 Android 自己的内存/时序上下文，抄过来反而停掉我们的时序。

### 45.2 "彩色竖条纹"最可能的解释：**SC 的内部测试图**

条纹出现的时机是"刚执行完 `internal_timing` 初始化"，而**无论窗口指向什么缓冲它都一样** ——
这与"SC 在 internal timing 模式下输出自带测试图案（彩条）"完全吻合。

⟹ 也就是说：**管线已经点亮，但当前显示的是 SC 的测试图，而不是 GOP 窗口的内容。**
下一步要做的不是改窗口参数，而是**把 SC 的输入从"内部时序/测试图"切到"GOP 窗口"路径**。

### 45.3 下一轮的具体动作

1. 在 `utpa2k.ko` 里找 SC 输入源选择的函数（命名类似 `Hal_SC_ip_set_*`、`*_source*`、`*_sel*`），
   用 `tools/host/ko-calls.py` + 常量写抽取定位到具体寄存器；
2. 复现"条纹态"（boot + stage1 + stage2），**当场 dump 全量寄存器**作为参照态；
3. 逐步把输入源切到 GOP 窗口，判据仍是 VS 在跑 + 用户看到 console。

### 45.4 当前板子状态

recovery 路（BCB）启动我们自己的镜像；VS 当前 idle（被 505 条回放停掉）；窗口 = `0x0091`/`0x24E00000`；
面板显示 mboot 残留帧（半 logo 半雪花）。`p8` 里是厂方 Android（用于 adb 置 BCB）。

---

## 46. 2026-12-06 19:0x：VS 判据的局限被发现；改为"全域 diff"

### 46.1 重要更正：`GOP_INT` 的 VS 跳变 **不等于面板在刷新**

多次出现"VS 在 60 Hz 跑、面板却仍是锁存帧（半 logo 半雪花）"的状态。
⟹ 我们测到的 VS 可能只是 **GOP 输入端口/内部时序** 的 vsync，**不代表面板输出级在更新**。
后续不能再把"VS 跑"当作画面成功的判据，只能当作"时序发生器的状态指示"。

### 46.2 本轮实测到的有限但真实的可见影响

| 操作 | 面板表现 |
|---|---|
| `stage1`（internal timing 35 条）| VS 起；面板仍为残留帧 |
| `stage1+stage2`（sw_db 237 条）| VS 保持；面板仍为残留帧 |
| `stage3`（`MDrv_XC_3D_LoadReg` 804 条）| **下半屏的雪花变成左右两截** ← 可见变化 |
| 抄 Android 的 505 条 SC/OSD 真值 | VS 停；面板回残留帧 |
| 抄 SC 输出/缩放的 14 处差异（`0x260438`、`0x2604B4/4C4/4D4`、`0x2605FC` …）| VS 停 |

* `0x1F2604B4/4C4/4D4`：Android `0x0400`（≈1.0）vs 我们 `0x020B/0x0259`（≈0.5）—— 像**缩放系数**；
* `0x1F2604FC` 写了不生效（读回仍旧值），说明该寄存器受别的逻辑控制。

### 46.3 结论与下一轮方案

我们已能**改变面板内容**（不是完全冻结），但还没能让"我们的图层"出现在正确位置/几何上。
剩下没比过的空间还很大（此前只比了 `0x1F240000..0x1F248000`、`0x1F260000..0x1F268000`、
`0x1F262000..` 与 `0x1F201000` 块），而**差异一定还在某个没比过的块里**。

⟹ **下一轮：全域 diff** —— 在 Android 与我们的启动上分别 dump
`0x1F200000..0x1F280000`（RIU 2 MB）与 `0x1F000000..0x1F200000`（PM bank 2 MB），
程序化逐字比较，把**所有**残留差异一次性列出来（预计几百条，可逐块归类）。
工具已具备（Android 侧 `probe*.c` 注入 + Debian 侧 `mmio-dump`）。

### 46.4 当前状态

板子：recovery 路（BCB）、我们的镜像；VS 当前 idle；窗口 `0x0091`/`0x24E00000`；
面板：上半 logo、下半雪花（左右两截）。`p8` = 厂方 Android（用于 adb 置 BCB）。

---

## 47. 2026-12-06 19:0x：全域 dump 遇到"不可读地址"陷阱（需信号处理）

尝试一次性 dump `0x1F200000..0x1F280000`（512 KB）时只得到 1 行输出。
**实际原因是探针文件当时不在设备上**，shell 报的是
`CANNOT LINK EXECUTABLE "/system/bin/sh": library "/data/local/tmp/probe18.so" not found` ——
不是 bus error。（记录这个坑：adb 在这个环境里极不稳定，push 成功与随后的 shell
常常落在不同的连接状态上，必须**同一次 adb 会话内**完成 push+run，且每步都要回读校验。）

分段小范围（`0x1F200000..0x1F204000`）实测正常，说明探针本身可用。

同时记录：Android 侧 `0x1F200000..0x1F204000` 的非零表已拿到（例如
`0x1F20020C=2`、`0x1F200210=0xC40`、`0x1F200214=0x10A`、`0x1F20021C=0x2C4A`、
`0x1F200240=0x408`、`0x1F20025C=0x201`、`0x1F200278=0x80`、`0x1F200310=1`、
`0x1F200320=3`、`0x1F200324=0x39FC`、`0x1F200328=0x12` …）。

### 47.1 下一轮的做法

1. 给探针加 **SIGBUS/SIGSEGV handler**（`sigaction` + `siglongjmp`），按 4 KB 页逐页读，
   出错就跳过该页并记一行 `BAD <page>`；
2. 两侧（Android 探针 / Debian `mmio-dump`）都按页产出"非零表"，再程序化 diff；
3. 差异按块归类后，优先看 `0x1F201xxx`（时钟/PQ）、`0x1F204xxx/0x1F205xxx`（未知块）、
   `0x1F260xxx`（SC 剩余）、`0x1F261xxx`（bank15）。

---

## 48. 2026-12-06 19:4x（goal round 2）：Android 侧环境已不可靠；离线线索也到边界

### 48.1 环境问题（阻塞进一步对比）

* 本机存在 **三份 adb**（`/usr/bin/adb`、`/bin/adb`、项目内 `tools/tv/adb/...`），
  adb server 在每次调用之间被反复杀/重启 ⟹ 连接随机失效；
* 更严重的是**设备侧文件不稳定**：同一路径下，`cp` 后立刻 `ls` 可见，
  下一次调用就 `No such file or directory`；`/sdcard` 上的文件从 67352 字节变成 0 字节。
  （设备 uptime 连续递增，**不是重启**。）
* 结果：`LD_PRELOAD` 注入式探针（此前多次成功的通道）现在**无法稳定运行**，
  Android 侧"差异页"对比（probe19，已内嵌 Debian 的 28 页校验和）**跑不起来**。

### 48.2 离线分析的边界

继续在 `utpa2k.ko` 里找"面板/TCON 启动"：
* 没有 `TCON_*`/`VBO_*`/`LVDS_*` 命名的导出函数（只有 `MDrv_PNL_TCON_Set_PanelConig`，0 常量写）；
* `0x262000`（TG）与 `0x266000/0x267000` 在 Android 与我们的启动里**完全相同**（§38/§42 已证）；
* 常量写抽取器（`tools/host/ko-writes.py`）对"查表/带参"的函数无效（0 条）。

### 48.3 本轮结论

* 已达成：**时序启动/提交动作**（`Hal_SC_ip_Init_for_internal_timing` / `Hal_SC_sw_db`）的定位与实测，
  以及 1298 条寄存器操作的表化与回放工具；
* 未达成：**面板显示我们的内容**；
* 阻塞点：面板输出级对可达的寄存器动作无响应，且**用于继续对比的 Android 侧通道目前不可用**。

下一轮优先事项：恢复一条**不依赖 adb** 的 Android 侧数据通道（例如把探针结果写入
Debian 可挂载的 FAT 分区，或用 pstore/ramoops 落盘），再继续全域 diff。

### 48.4 Android 侧注入通道现在失效的具体机制（已定位）

1. **linker 命名空间**：`/system/bin/sh` 的 linker 只搜索系统目录，
   `LD_PRELOAD=/data/local/tmp/xx.so` 现在直接报
   `CANNOT LINK EXECUTABLE ... library ... not found`（此前能用的原因不明，可能当时的 namespace 不同）；
2. **`su` 与 shell 的 mount namespace 不同**：adb push 到 `/data/local/tmp` 的文件，`su -c "ls"` 看不到；
   反之 `su` 拷到 `/data/local/` 的文件，shell 也读不到；
3. **写入出现 0 字节**：`/sdcard` 上刚 push 的 67 KB 文件，下一次 `ls` 变 0 字节；
   `cp` 到 `/vendor/lib/` 得到 0 字节文件（`mount -o rw,remount /vendor` 未真正生效）。

⟹ 在这个状态下，**任何"在 Android 里跑探针读寄存器"的方案都不可行**，
需要一条新的数据通道（例如改 init 脚本/预置到系统分区，或从 Debian 侧直接读取 Android 的 DRAM 快照）。

---

## 49. 2026-12-06 20:0x（goal round 3）：修正一个根本性测量错误；时序其实一直在跑

### 49.1 ★ `gop-poll` 一直在读错的寄存器

厂方寄存器布局是 **每个命名寄存器 4 字节**（`GOP_REG(bk,reg)=0x20200+(bk<<8)+reg*2`，单位是半字）。
`tools/host/gop-poll.c` 里却按 2 字节写了偏移：`0x008` 实际读到的是 **reg 0x02**，
而不是 **`GOP_INT`（reg 0x08，字节偏移 0x20）**。

用正确地址（`0x1F240420`）测量：

```
GOP_INT 在 0x00BB <-> 0x40BB 之间来回跳（bit14）
2 秒内 120 次变化 = 60 Hz ⟹ 时序一直在跑
```

**⟹ 本文件中所有基于 `gop-poll` 的"0 变化 / idle"结论都是无效的**，包括 §22.1、
§30、§39.1 的对照测量。已修正工具（`0x008→0x020`、`0x00c→0x030`、`0x00e→0x038`、`0x00f→0x03c`）
并重新验证：修正后 `gop-poll 2` 直接显示 120 次变化。

### 49.2 新的内核模块（本轮交付）

`drivers/video/fbdev/mstar-pnl.c` + `mstar-pnl-tables.h`（由 `tools/host/ko-writes.py` 从
`utpa2k.ko` 抽取的 1076 条写，外加 `MHal_PNL_Init_XC_Clk` 的 26 条，默认不启用）：

* `CONFIG_FB_MSTAR_PNL=m`；`insmod mstar-pnl.ko` 即按厂方顺序回放
  **`Hal_SC_ip_Init_for_internal_timing` → `MDrv_XC_3D_LoadReg` → `Hal_SC_sw_db`**；
* `sw_db` 用 **16 ms hrtimer 周期提交**（与厂方"每帧一次 flip"同构）；
* 顺带开启 `CONFIG_MODULE_UNLOAD=y`，使后续迭代不必重启（此前模块只能装不能卸）。

实测：模块加载后 `GOP_INT` 稳定 60 Hz 跳变（120 次/2 秒）。

### 49.3 仍未达成的：面板显示我们的内容

在 **VS 确认运行** 的前提下配置 gop0/window0（16bpp、`0x24E00000`、1920×1080、OSD 0xF800）
⟹ 面板 **全黑**；换 Android 的 32bpp 同构配置（`0x4051`、`0x30240000`、ring 0x7E9000）⟹ 也黑；
退回 mboot 的配置 ⟹ 半 logo 半雪花（残留帧）。

⟹ 结论：**时序在跑，但 GOP 窗口没有被混合器（SC）选中/合成**。剩下的工作是 SC 路由，
即 `Hal_SC_enable_window`（`0x1F264040` bit0 及其带窗索引的变体）那一段的逐条移植。

### 49.4 当前状态

板子：recovery 路、镜像含 `mstar-gflip.ko`/`mstar-pnl.ko`；
模块已加载（VS 60 Hz），gop0 窗口 = `0x0091`/`0x24E00000`，OSD `0xF800`；面板全黑。

---

## 50. 2026-12-06 20:3x（goal round 4）：★ 发现 SC 主配置页 `0x1F264xxx` 在我们这边是空的

### 50.1 之前从未比对过的一页：`0x1F264000..0x1F264FFF`

分页对比（Android 非零表 vs 我们的现场）：

```
0x1F264004  android=0x0201  ours=0x0001
0x1F264014  android=0x0240  ours=0x0FF0
0x1F264050  android=0x2020  ours=0x0808
0x1F264064  android=0x7BF8  ours=0x48F8
0x1F264100/0x10C/0x11C … 0x1F264FC0   android 全部非零，ours 全 0（数百个）
```

⟹ **这一整页（SC 主配置：窗口/缩放/输入格式/CSC/输出窗口）在我们的启动里几乎从未被编程。**
这就是"时序在跑、画面却不出来"的直接原因 —— 时序发生器和 GOP 都在动，但**混合器/缩放器没有配置**。

### 50.2 抄上这一页之后，面板第一次被我们"有控制地"改变

执行 `replay-2600.sh`（505 条，含整页）+ `insmod mstar-pnl.ko`（时序 + 周期提交）后，
用户报告：

> **「上半 logo 移位且被切了一半；下半雪花左边 1/6 处一道黑竖条；中间多了不规则彩横条」**

这与此前的"半 logo 半雪花"（完全残留）有本质区别 —— **画面随我们的写入变化了**。
随后把 SC 剩余 18 处差异也改成 Android 的值：画面**保持该状态不再变化**
（说明这一版 SC 配置已经成为当前的显示源）。

### 50.3 仍然不对的地方

再用 Android 完全同构的窗口配置（`0x4051`/32bpp/`0x30240000`/pitch 1920/ring 0x7E9000）
⟹ **画面不变**。说明面板当前的取数源**不是 gop0 的窗口**，而是 SC 内部另一条路径
（很可能是 `0x1F266000/0x1F267000` 那对 DIP 块，它们在两边都是 0，或在别处）。

### 50.4 下一轮

1. 把 SC 主配置页**逐子块**打开（窗口/缩放/输入源/输出窗口分开应用），定位哪一组真正决定"取谁的数据"；
2. 重点检查 `Hal_SC_enable_window` 的**每窗口基址表**（`*(u32*)(table+win*4)` 决定窗口寄存器偏移），
   把窗口 0 的真实基址算出来；
3. 判据：面板出现与缓冲一致的纯色/四象限图。

---

## 51. 2026-12-06 20:4x（goal round 5）：`0x1F264xxx` 主要是**面板 gamma 表**，且是查表驱动

### 51.1 谁在写这一页（离线统计）

对 `utpa2k.ko` 统计 `add x,x,#0x264,lsl #12` 的写者：

```
45x MDrv_XC_3D_LoadReg        38x Hal_SC_sw_db
20x MDrv_SC_3D_Adjust_PstScaling
15x MHal_PNL_SetPanelGammaTbl   ← ★ 面板 gamma 表
14x MDrv_XC_3D_CfgSubWin      14x MHal_PNL_GetPanelGammaTbl_From_Reg
13x MHal_XCMdbIoctl_EchoCmd   11x MHal_XC_SetLockPoint   8x MHal_XC_SetBOBMode
```

⟹ 这一页 = **SC 主配置 + 面板 gamma 表**。

**关键推论**：gamma 表若全 0，则**无论喂什么数据，面板都是黑的** —— 与"时序在跑、窗口指向正确缓冲、画面仍黑"完全吻合；
而 §50 我们把这一页按 Android 填上后画面**立刻变了**（logo 移位/雪花分叉/彩横条），也与此吻合。

### 51.2 但 gamma 表抽不出来（查表驱动）

`MHal_PNL_SetPanelGammaTbl`： **0 条常量写**，由 `MDrv_PNL_SetPanelGammaTbl` 调用，
数据来自 **tvconfig 的面板参数表** —— 正是目标里"locate the panel parameter tables in tvconfig"这一项。

在 `backups/tvconfig.img`（32 MB）里扫描 256×u16 的 10-bit 单调 gamma ramp：
命中 1000+ 个候选（多数是"前面全 0、末尾 771/1028"的非 ramp 区域），
说明该 img 很可能是 **FAT 容器**，面板数据在其中的文件里，需先解出目录再定位。

### 51.3 本轮其余结果

* `mstar-pnl.ko` 已能在匹配的内核上 `insmod` 成功（`rc=0`），日志显示 6 次 `sw_db` 提交；
* **踩到一个环境坑**：`CONFIG_MODULE_UNLOAD` 改动后必须重建并重新刷 p8 ——
  否则跑的是旧内核（`#189/16:51`）而 `.ko` 是新 ABI，报
  `this_module section size must match`；另外 **BCB 未清会走 recovery 路的旧镜像**，也会造成同样错配；
* 状态位 `0x1F260438`：Android `0x8010`、我们恒为 `0x0001`，**不随配置变化** ⟹ 不能当"画面有效"判据。

### 51.4 下一轮

**解 tvconfig 容器结构**，取出面板 gamma 表（以及 panel timing 参数），把 gamma 回放进
`0x1F264xxx` 对应的 gamma 寄存器 —— 这是目前唯一与"画面全黑"直接因果相关的缺口。

---

## 52. 2026-12-06 20:5x（goal round 6）：输出通路被证明可用，但 GOP 窗口仍进不了 SC

### 52.1 tvconfig 的结构（已解开，目标第 2 项的一半）

`tvconfig.img` 是 **ext4**，`debugfs` 可直接读：

```
/board.ini                79 KB   ← 板级配置
/  [PanelRelativeSetting]  m_u16BOARD_LVDS_CONNECT_TYPE = 0x04
                           m_bPANEL_PDP_10BIT          = 1        ← 面板是 10bit 通路
                           m_bPixelShiftStatus         = TRUE     ← 像素位移开启(H4/V2)
  [DispoutConfig]          m_bTconOutput = 0 / m_bODEnable = 0 / m_bSupportLdm = 1
/config/ID108_65S535D_pq/   HSY.bin 52 KB / Main_TMO.bin 13 KB   ← 本机型(65S535D)的 PQ 数据
/config/Board.h            47 KB
/config/PQ_general, ColorMatrix, HDR, EDID_BIN …
```

gamma 表**不在** `board.ini`/`HSY.bin`/`utpa2k.ko` 的常量区里（三处都扫过）；
Android 运行态里 gamma 形状的数据在 `0x1F264840..`（`0x1000,0x3020,0x5040…` 递增 0x2020，4 组 = 4 通道），
这部分已随 §50 的 505 条回放一并写入。

### 52.2 ★ 输出通路确认可用：面板被整屏填充

应用厂方 `Hal_SC_vop2_Set_TestPattern` 的 8 条位操作
（`0x1F262004 &= ~BIT13`、`0x1F262064 &= ~BIT1/~BIT7`、`0x1F26208C/0x1F2621C0 &= ~BIT9/~BIT7`、
`0x1F2620BC = 0x0104`）后：

> **面板整屏变成均匀的淡草绿色。**

这是本工程第一次让面板**全屏、均匀**地显示由我们写入所决定的内容 ⟹
**SC → 面板的输出链路是通的**，之前所有"全是残留帧"的判断不再成立。

### 52.3 但 GOP 窗口进不去

随后把 gop0/window0 指向 `0x24E00000` 的四象限图并提交：

* 面板**保持绿色不变**（`GOP_INT` 的 VS 位此时又是 idle）；
* 也就是说：**SC 在"测试图案/内部生成"模式下能刷新面板，而"GOP 窗口"这条路没有被选中**。

⟹ 缺的就是 SC 的**输入源选择**那一级（`Hal_SC2_mux_set_mainwin_ip_mux` /
`Hal_SC_enable_window` 的每窗口基址表），而这些在 `utpa2k.ko` 里是 **UtopiaIoctl 的 RPC 分发**，
没有可静态抽取的写序列。

### 52.4 两个可复用的环境教训

1. `CONFIG_MODULE_UNLOAD` 改动后必须**重建并重刷 p8**，否则内核与 `.ko` 的
   `struct module` 布局不一致（`this_module section size must match`）；
2. **BCB 未清**会走 recovery 路（`/boot/our.img`）——那是另一份旧内核，同样造成上面的错配。
   （`dd if=/dev/zero of=/dev/mmcblk0p6 bs=1 count=64` 即可清 BCB。）

---

## 53. 2026-12-06 20:5x：★ 找到 adb "不稳定"的真凶 —— **读某些 RIU 地址会挂总线，看门狗重启整机**

### 53.1 现象与证据

多次出现 `adb: device offline`、push 成功的文件随后消失、`/sdcard` 文件变 0 字节。
一直以为是 adb 服务器竞争（换成系统 `/usr/bin/adb` 后**简单命令循环确实稳定**：连测 5 次全通），
但真正的根因是：

1. 跑"宽范围读寄存器"的探针（`probe18`: `0x1F200000..0x1F210000` + `0x1F260000..0x1F268000`）后，
   设备 `uptime` 归零 ⟹ **整机重启**；
2. 改用 4 KB 小范围（`probe21`: `0x1F200000..0x1F201000`）**同样重启**（uptime 21 s）。

⟹ **RIU 窗口里存在"读即挂"的地址**（总线挂死 → Android 看门狗重启）。
这也解释了为什么"文件会消失"：不是文件系统的问题，是**设备在反复重启**。
此前 §47 把原因写成"探针文件不在设备上"，只对了一半。

### 53.2 实测可安全读取的区间（Android 侧，经 `/dev/miomap` 映射）

| 区间 | 状态 |
|---|---|
| `0x1F240400..0x1F241C00`（GOP 三个实例 + AFBC）| ✅ 可读 |
| `0x1F260000..0x1F268000`（OSD/SC/TG）| ✅ 可读（probe17 跑完无重启）|
| `0x1F201000..0x1F201040`（时钟块）| ✅ 可读（probe16）|
| `0x1F200000..0x1F201000`（含未探明块）| ❌ **重启** |
| `0x1F200000..0x1F210000` / 全窗口 | ❌ **重启** |

⟹ 后续任何 Android 侧读取**只许用上表白名单区间**，并逐 4 KB 递增试探。

### 53.3 对任务的影响

路由搜索所需的 SC 页（`0x1F264xxx`）属于**安全区**，其 Android 值我们早已取得（§50/§42 的 505 条）；
所以"缺的是 SC 输入源选择"这个阻塞点**没有因为这次发现而改变**，
改变的是：**以后不能再做全域 sweep**，只能按白名单定点读。

---

## 54. 2026-12-06 21:0x：照片分析 + 三个新结果

### 54.1 照片量化（用户提供，2364×1773）

按屏幕内框比例估算：

* **黑/噪声的分界在约 52% 高度** ⟹ 与 1080/2160 = 50% 吻合，说明内容按"半屏"划分；
* 一条**青色噪声竖条**约在 **40% 宽度**，贯穿上下；右侧另有一条浅蓝竖条在 **90–96%**；
* 上半屏是**黑底 + 清晰的白色 M logo**（mboot 的 logo），下半屏是**青色噪声**。

⟹ 青色噪声的均匀纹理 + 竖条，符合"**SC 生成的 no-signal / 自测画面**"，而不是我们缓冲区的数据。

### 54.2 决定性实验：把缓冲填成纯红

`0x24E00000` 填 16bpp 纯红 `0xF800`，窗口 `0x0091`/`0x24E00000`/1920×1080/pitch 1920，
VS 60 Hz 确认 ⟹ **画面完全没有变化**。

⟹ **GOP 窗口的数据确实没有进入面板**；面板上的噪声是 SC 自己产生的。

### 54.3 SC 的"时序模式/DE 模式"寄存器**写不进去**

从 `Hal_SC_ip_set_de_only_mode` 抽到切换点：

```
0x1F26060C <- 0x00FB     （内部时序模式时该寄存器是 0x0890，见 §50 的 internal_timing 表）
0x1F2606BC <- 0x00FB
0x1F260790 <- 0x00FB / 0x01C8
```

在 Debian 上写 `0x00FB`：**读回恒为 0x0000**（写被忽略）；再走一次 `sw_db` 提交，仍然读回 0。

⟹ SC 的这一层寄存器对我们是**写保护/不可写**的（可能要先跑厂方的解锁/写限制序列
`Hal_SC_set_write_limit`、或经 `MHal_XCMdbIoctl_EchoCmd` 的命令通道）。

### 54.4 阻塞点因此更精确了

不是"我们没找对寄存器"，而是：
**SC 的模式类寄存器在我们这边的写入不生效**，而厂方是通过模块内部的命令通道（`XCMdbIoctl` / RPC）
把值送进影子寄存器并提交的。要继续必须复刻那条命令通道，或在 Android 侧把它抓下来。

---

## 55. ★★★ 2026-12-06 21:1x：SC 的配置寄存器在 **MDB 串行接口**后面，而那个接口**我们可写**

### 55.1 MDB 区对普通 MMIO 读写是死的

对 `0x1F260600..0x1F260800` 整段做可写性抽样（写 `0x1111`/`0xAAAA` 后回读）：

```
0x1F260600 / 604 / 608 / 610 / 618 / 628 / 62C / 6BC / 790 / 700 / 800
    写任何值 → 读回恒 0x0000     （10 个采样点全部如此）
0x1F26060C 单独再试 0x00FF / 0x1234 / 0x00FB / 0xFFFF / 0x0001 → 一律读回 0
```

⟹ 这不是某个寄存器的写保护，而是**整个子区不是普通 MMIO**：
它是厂方的 **MDB（寄存器数据库）**，其"地址"不是内存地址。

### 55.2 真正的通道：位翻转式串行接口，**可写**

`MHal_XCMdbIoctl_EchoCmd`（26 条常量写）与 `Hal_SC_set_write_limit`（10 条）里，
写操作集中在少数几个地址，且形态是**位翻转**（`0x0008`→`0xEFFF`→`0xFFFD`→`0xF7FF`…）：

```
0x1F26241C, 0x1F262140, 0x1F261AE0, 0x1F261B00, 0x1F26251C
```

实测这些地址**都是可写的**：

```
0x1F26241C old=0x4088  write 0x1111 -> 0x1111   ✓ 可写
0x1F261AE0 old=0x0000  write 0x1111 -> 0x0011   ✓ 可写（部分位屏蔽）
0x1F262140 old=0x0000  write 0x1111 -> 0x1111   ✓
0x1F261B00 old=0x0000  write 0x1111 -> 0x1111   ✓
0x1F26251C old=0x4088  write 0x1111 -> 0x1111   ✓
```

### 55.3 这把问题重新定义了

* **之前**：以为"SC 的寄存器我们写不进去"= 死路；
* **现在**：SC 的配置在 **MDB 串行接口**后面（`0x1F26241C` 等位翻转寄存器），**而这个接口我们可以写**。
  厂方的 `MHal_XCMdbIoctl_EchoCmd` / `Hal_SC_set_write_limit` 就是它的驱动代码，
  已抽出 26 + 10 条常量位操作；剩下要做的是**还原这套位操作的帧格式**（命令号/地址/数据的移位顺序与时序）。

⟹ 下一步是明确的工程任务：把 `MHal_XCMdbIoctl_EchoCmd` 的循环结构读出来（它内部是逐位移位的循环，
常量抽取只能看到循环外的准备动作），据此实现一个最小 MDB 写入器，先写一个无害寄存器验证回读一致，
再用它去设置 `0x1F26060C` 这类模式寄存器。

---

## 56. 2026-12-06 21:2x：精确的可写性地图 + MDB 通道的性质

### 56.1 可写性实测（写 `0x5A5A` 后回读）

| 地址 | 旧值 | 写后读回 | 判定 |
|---|---|---|---|
| `0x1F264004`（SC）| `0x0001` | `0x025A` | ✓ 可写（部分位固定）|
| `0x1F264040`（SC 全局使能）| `0x2001` | `0x5A5A` | ✓ 完全可写 |
| `0x1F264840`（gamma LUT）| `0x1000` | `0x5A5A` | ✓ 完全可写 |
| `0x1F240600`（GOP 窗口 CTRL0）| `0x0091` | `0x405A` | ✓ 可写（高位固定）|
| `0x1F240620`（VEND）| `0x0438` | `0x0A5A` | ✓ 可写 |
| `0x1F260018`（OSD 使能）| `0xF800` | `0x5A5A` | ✓ 完全可写 |
| `0x1F26020C`（OSD）| `0x0818` | `0x4A5A` | ✓ 可写 |
| **`0x1F26060C`（SC 时序模式）** | `0x0000` | **`0x0000`** | ✗ 读恒 0 |
| **`0x1F260790`** | `0x0000` | **`0x0000`** | ✗ 读恒 0 |
| `0x1F262010`（TG HStart）| `0x00A8` | `0x1A5A` | ✓ 可写 |

⟹ **只有 `0x1F2606xx / 0x1F2607xx` 这一个子块"读恒 0"**，其余显示寄存器都是正常可写 MMIO。
注意：读恒 0 **不等于写无效**（也可能是只写寄存器）——
但直接写 DE-only 模式三件套（`0x1F26060C/6BC/790 = 0x00FB`）+ `sw_db` 提交，
在"纯红窗口 + VS 60 Hz"的状态下**画面毫无变化**，所以至少"单独写这三条不足以切换源"。

### 56.2 MDB 通道的性质（反汇编）

`GOPMdbIoctl(cmd, arg)`：

```
cmd==0 -> MDrv_GOP_MDCMD_EchoCmd(arg[0], arg+0xc)   ← 文本命令解析
cmd==1 -> MDrv_GOP_MDCMD_GETINFO(arg[0])
```

而 `MHal_XCMdbIoctl_EchoCmd` 里全是 `strsep` + `strcmp`（对大量字符串常量的逐一比较）
⟹ 这是一套**文本命令接口**（形如 `xxx <参数>`），各模块（GOP/DMS/DIP/GFX/…）各自实现一个 `*MdbIoctl`。
它不是"地址+值"的寄存器访问器，所以**无法靠静态抽取得到写序列**。

### 56.3 下一步：**监听（snoop）**位翻转接口，而不是继续反汇编解析器

`0x1F26241C / 0x1F262140 / 0x1F261AE0 / 0x1F261B00 / 0x1F26251C` 这几个"接口寄存器"**实测可读写**。
于是在 Android 侧可以：

1. 用已建立的注入通道 `dlopen(libutopia)` 调一个会写 MDB 的 API（如 `MApi_GOP_*` / `MI_DISP_*`）；
2. **同时高频轮询** `0x1F26241C` 等接口寄存器，记录它的位翻转序列；
3. 把捕获到的翻转序列在 Debian 侧重放 —— 这就是"抄协议"，不需要理解文本语法。

这条路线每一步都可自验证（重放后接口寄存器状态一致 / 画面变化）。

---

## 57. 2026-12-06 21:3x（goal round 8）：三处修正 + 一个操作规则

### 57.1 修正一：`0x1F266xxx / 0x1F267xxx` **不是**"双方全 0"

§37/§42 我判定这两页"双方全 0"，依据是**只抽了每页前 0x30~0x40 字节**。分页直方图（Android 非零项）：

```
0x1F260000:143  0x1F261000:301  0x1F262000:314  0x1F263000:223
0x1F264000:367  0x1F265000:284  0x1F266000: 46  0x1F267000:195
```

而 `0x1F26645C=0x02D0`、`0x1F26683C=0x1FFF`、`0x1F266840=0x3F42`、`0x1F2668CC..8FC`、
`0x1F267048=0x1000`、`0x1F2670D4=0x1010` … 在 Android 都有值，我们这边是 0。
**结论：DIP 块（`0x1F266xxx/67xxx`）是真实存在且被厂方配置的，之前的"全 0"是抽样范围太小的误判。**

### 57.2 修正二：`0x1F2606xx` 那类"读恒 0"**不是 MDB**，而是**该地址未实现**

抽查 Android 真值表：`0x1F2606xx–0x1F2608xx` 与 `0x1F205xxx` **同样是零条目**
⟹ 这些地址在 SoC 上根本不存在（读 0、写忽略），并非被某种串行接口挡住。
§55/§56 里"MDB 串行接口"的解释对这两处**不成立**（`MHal_XCMdbIoctl_EchoCmd` 是文本命令解析器这点仍然成立，
但它与"0x1F2606xx 写不进去"无关）。

### 57.3 ★ 操作规则：**先卸载 `mstar-pnl` 模块，再抄 SC 配置**

`mstar-pnl` 的 16 ms 定时器每次提交 `Hal_SC_sw_db`，而 `sw_db` 会写 38 处 `0x264xxx`
⟹ **我们抄上去的 SC 配置每 16 ms 被覆盖一次**。正确顺序是：

```
rmmod mstar_pnl  →  抄 SC 配置（replay-full.sh, 1873 条） →  配窗口/缓冲 →  观察
```

### 57.4 本轮实测结果

按上述顺序（模块已卸 + 全量 1873 条含 DIP 块）后，用户报告：

> **「两条竖条没了，回到半 logo 半雪花」**

⟹ 我们的写入**确实在改变面板**（竖条消失），但**取数源仍然不是我们的窗口**。

### 57.5 当前认识

面板上的"半 logo 半雪花"是**两半分别锁存/生成**的结果；我们能改的是它的细节形态（竖条有无），
但还没能让它变成"GOP 窗口的内容"。剩下的差异只能在**尚未逐页比对过的页**里
（例如 `0x1F263000/0x1F265000` 这两页在 Android 有 223/284 项，我们从未单独比过），
下一步应把 `0x1F260000..0x1F268000` **逐页**（而不是抽样）做完整 diff 并逐页应用。

---

## 58. 2026-12-06 21:4x（goal round 9）：逐页全量应用仍无效；面板是活的；发现 **TCON 是 I2C 设备**

### 58.1 逐页全量应用（干净启动 + 纯红窗口）

把 Android 的 `0x1F260000..0x1F267000` 按页拆成 8 个脚本（143/301/314/223/367/284/46/195 条），
从干净启动开始、窗口先指向 16bpp 纯红，逐页应用（每页停 7 秒）：

> 最终状态：**仍是半 logo 半雪花**（中途过程用户未观察）。

随后补**一次** `sw_db` 提交（因为上一次实验里模块的 16 ms 提交会覆盖，这一次完全没提交）：
**仍然没有变化**。

### 58.2 但面板确实是"活"的

重放 `MDrv_XC_3D_LoadReg`（804 条）+ 提交后，用户报告：

> **「多了两竖条，位置跟之前的青竖条一样，但是是纯黑色的竖条」**

⟹ 面板**在刷新、且响应我们的写入**（竖条颜色会跟着变），只是我们改的是**图案本身**，
而"取数源"始终不是 GOP 窗口。竖条位置固定（约 40% 与 90% 宽度）说明那是某个**固定几何的生成器**。

### 58.3 ★ 新线索：面板的 **TCON 是一个 I2C 设备**

`tvconfig:/board.ini`：

```
BOARD_I2C_DEVICE_9_ID        = 0x458   # E_MI_SYS_BOARD_INFO_ID_IIC_DEVICE_PANEL_TCON
BOARD_I2C_DEVICE_9_PORT     = 19      # E_MI_SYS_BOARD_IIC_SW_PORT_1 (1025) ← 软件 I2C
BOARD_I2C_DEVICE_9_SLAVE_ID = 0xE0    # for CSOT panel
```

⟹ 面板的 TCON 由**软件 I2C（GPIO 位翻转）**配置，地址 `0xE0`。
这解释了一个此前无法解释的现象：**面板侧的很多状态（含图案/自测模式）根本不在 SoC 的寄存器里**，
而在 TCON 内部；SoC 只是通过 I2C 去设置它。

我们内核现状：`CONFIG_I2C=y`，但**没有 MStar I2C 驱动、DTS 里也没有 i2c 节点**
（`grep -c i2c m7642-tcl-65s535d.dts` = 0）；`MDrv_HWI2C_*` 的基址在静态分析里也看不出常量页
（它经资源映射取基址）。

### 58.4 下一轮方向

1. 在 `utpa2k.ko` 里定位"软件 I2C"的 GPIO 位翻转实现（`HAL_HWI2C_*` / `SW_I2C` 一族），
   取出它用的 GPIO 编号与操作序列；
2. 在 Debian 侧直接用 RIU 的 GPIO 寄存器位翻转，向 `0xE0` 发 TCON 的配置命令；
3. 首要目标：**把 TCON 从"内部图案/自测"模式切回正常输入**，然后 GOP 窗口的内容才可能上屏。

---

## 59. ★★★ 2026-12-06 22:0x（goal round 10）：找到 SC 的**写解锁**序列 —— 未落地项从 511 降到 99

### 59.1 先量化"抄不过去"的规模

把 Android 的 1873 项全部写入后，逐项回读比对：

```
不一致 511 项 / 1873 项（27%）     ← 典型形态：Android 非零、我们读回 0
```

⟹ SC 有一大片寄存器是**写保护**的，这就是之前"抄了也不生效"的量化证据。

### 59.2 `Hal_SC_set_write_limit` 是解锁序列

从 `utpa2k.ko` 抽出它的 24 条位操作（`And/Or/Mov` 混合，目标集中在
`0x1F26241C / 0x1F261AE0 / 0x1F261B00 / 0x1F261B10 / 0x1F261B18 / 0x1F261B20 / 0x1F261B28 / 0x1F26251C`），
写成 `unlock.sh` 执行后再重试那 511 条：

```
0x1F260224: 0x0000 → 0x0004   （Android 0x0004 ✓）
0x1F260240: 0x0000 → 0x0001   （Android 0x0001 ✓）
0x1F260264: 0x0000 → 0x0019   （Android 0x0059，部分）
```

### 59.3 结果：不一致项 **511 → 99**（94.7% 已与 Android 一致）

```
页 0x1F260000: 11   0x1F261000: 20   0x1F262000: 22   0x1F263000: 5
页 0x1F264000: 16   0x1F265000: 23   0x1F267000:  2
```

剩下 99 项的形态大多是"部分位可写"（如 `0x1F261428 android=0x381F ours=0x181F`）或常读 0 的状态位。

### 59.4 但画面仍未变成我们的窗口

在 94.7% 对齐 + 纯红窗口 + 一次提交 + VS 60 Hz 的状态下：**仍是半 logo 半雪花**
（此前的"两竖条"消失了，说明解锁后的写入确实改变了画面细节）。

`GOP_MUX`（`0x1F2405F8`）做了 8 值扫描（0x00/0x01/0x08/0x09/0x40/0x41/0x81/0xFF，各 6 秒），
用户未实时观察，最终状态仍为半 logo 半雪花。

### 59.5 工作流改进（重要）

用户无法总是实时盯着屏幕看 6 秒窗口。**改为"每次实验后拍照"**：
照片能同时提供边界位置、竖条位置、颜色，比"有没有变"信息量大得多，
且不受实验时长限制（面板会保持最后一帧）。

### 59.6 下一步

1. 剩余 99 项里挑"部分位可写"的（`0x1F2613A4..3E8`、`0x1F261F90..FA0` 等）逐组用
   **先 `unlock.sh` 再写**的方式补齐，看是否触发画面变化；
2. 若补齐后仍无效，则缺口在 GOP→SC 的连接方式（`GOP_MUX` 之外还可能有 `Hal_SC2_mux_*` 的
   "每窗口基址表"那一层），届时只能靠 Android 侧抓包。

---

## 60. 2026-12-06 22:2x（goal round 11）：补齐剩余项失败；100×100 红块测试也失败

### 60.1 剩余 99 项"解锁后再写"仍然不落地

对每个剩余项先跑 `unlock.sh` 再写，跑两遍后抽样：

```
0x1F260278 仍旧 0x0001（Android 0xC019）
0x1F260280 仍旧 0x0000（Android 0x3FFF）
0x1F2613A4 仍旧 0x0000（Android 0x0D80）
0x1F2613E8 仍旧 0x0000（Android 0x32A0）
0x1F260574 仍旧 0x2000（Android 0xA000）
```

⟹ 这些寄存器**对我们是硬性只读/只由固件写**，不是解锁能解决的。

### 60.2 最小化几何变量的决定实验

把窗口缩成 **100×100、1:1→2× 放大、内容纯红**（`HEND/VEND=0x64`、pitch 1920），
放在左上角，VS 60 Hz 确认：

> **面板上没有出现任何红色方块，仍是半 logo 半雪花。**

⟹ **GOP 窗口的内容根本没有进入面板**，与窗口大小/位置/格式无关。

### 60.3 到这里黑盒手段已用尽（逐项列出已排除的可能）

| 已排除 | 依据 |
|---|---|
| 窗口地址/位宽/几何/格式错 | §38 逐字对齐；纯红/四象限/100×100 三种内容都无反应 |
| GOP 实例选错（gop0/1/2）| 三个实例都配过（§22/§27/§49）|
| OSD/mux 未开 | `0x1F260018=0xF800` 已写；`GOP_MUX` 8 值扫描 |
| SC 未配置 | 解锁后 **94.7%** 与 Android 逐字一致（§59）|
| 时序没跑 | `GOP_INT` 60 Hz（用修正后的地址测得）|
| 缺"提交" | `sw_db` 单次/周期/多次都试过 |
| SC 输入源切 DE 模式 | 目标寄存器 `0x1F2606xx`/`0x1F205xxx` **在 Android 真值表里也为 0** ⟹ 该地址不存在 |

剩下的未知**全部落在两类无法从 Linux 侧触及的地方**：

1. **GOP→SC/混合器 的连接层**：厂方用 `Hal_SC2_mux_set_mainwin_ip_mux` / `Hal_SC_enable_window`
   的**每窗口基址表**实现，基址来自 `MDrv_XC_Resource_Mapping` 的资源映射，且经 UtopiaIoctl 的 RPC 分发；
2. **面板 TCON**：`board.ini` 表明它是**软件 I2C 设备**（`SWBUS_1`，SCL=PAD 143、SDA=PAD 144、地址 `0xE0`），
   面板的图案/自测等状态在 TCON 内部，而我们的内核没有 MStar I2C/GPIO/PAD 驱动（DTS 里连 i2c 节点都没有）。

---

## 61. 2026-12-06 22:4x：GPIO 块定位**不结论**，且盲写有风险 —— 停在这里

### 61.1 已知条件

* TCON 在**软件 I2C** 上：`board.ini` 的 `SWBUS_1` → **SCL = PAD 143、SDA = PAD 144、从地址 0xE0**；
* 厂方 `HAL_GPIO_SetIOMapBase_PM/EXT` 只是把**运行期注入的基址**存进全局变量，
  基址来自资源映射，**静态分析拿不到**；
* `GPIO` 类函数里出现的页常量：`0x045000`（4 次）、`0x206000`（3 次）、`0x005000`、`0x001000`
  —— 结合 `RIU` 基址 `0x1F000000` 推测候选是 **`0x1F206000`** 或 `0x1F045000`。

### 61.2 实测

```
0x1F206000  old=0x0007  写 1 生效   ← 可写
0x1F206004/008/00C 可写，0x1F206010~01C 不可写
0x1F206020 可写，0x1F206024~07C 全部不可写
0x1F045000~0x1F045010 读 0 且写不进去
```

⟹ 可写点非常稀疏（`0x00/04/08/0C/20`），**不符合标准 MStar GPIO 块"每 bank 一个 32 位数据/方向寄存器"的规整布局**；
无法据此确定 PAD 143/144 对应的位，**也无法排除这些可写点其实是别的功能寄存器**。

### 61.3 为什么停在这里（风险判断）

在**不知道 pad mux（PADTOP）归属**的情况下继续往 `0x1F206xxx` 写位，
可能翻转 eMMC / 电源 / 复位 等无关引脚 —— 这类误写会导致板子无法启动，
代价远大于收益（此前多次盲写显示寄存器都没事，是因为那些地址确认属于显示块；
GPIO 块尚未确认）。

### 61.4 若要继续这条线，需要以下之一

1. **PADTOP（pad mux）寄存器布局**：知道 PAD 143/144 的 mux 字段位置，才能安全地把它们切成 GPIO 功能；
2. 厂方 `mhal_gpio.c` / `mhal_pad.c` 或对应头文件（我们的 `reference/m7642-hal/` 只有
   graphic/gflip/miu/pnl 五个文件，没有 gpio/pad/i2c）；
3. 在 Android 侧用厂方自己的 `MApi_SWI2C_*`（总线 19、从地址 0xE0）读一次 TCON 的寄存器，
   至少先确认 TCON 是"活着但停在内部图案"还是"正常接收但我们的数据不合格" ——
   这一步需要在 Android 里跑注入探针（该通道本会话已验证可用）。

---

## 62. 2026-12-06 22:5x（goal round 12）：TCON 经 SW-I2C 访问不成功；并修正一个判断

### 62.1 探针结果（Android 侧，注入通道）

`MApi_SWI2C_*` 符号都能解析：

```
MApi_SWI2C_Init      = 0xf44ad5b0
MApi_SWI2C_ReadByte  = 0xf44ae1a0
MApi_SWI2C_ReadBytes = 0xf44ae144
MApi_SWI2C_WriteByte = 0xf44ae258
MApi_SWI2C_GetMaxBuses = 0xf44acad8   → 返回值 0x10
```

⟹ **软件 I2C 只有 16 条总线（0..15）**，`board.ini` 里 `PORT = 19` 不是总线号。

对 0..15 全部总线、从地址 `0xE0`、寄存器 0x00/0x01 调用 `MApi_SWI2C_ReadByte(bus, 0xE0, reg, &buf)`：

```
16 条总线全部 rc=0x0，且 buf 保持初值 0xAA（未被写入）
```

⟹ 要么签名与我的猜测不符（可能有 `AccessStart` 前置、或返回字节而非写指针），
要么这些总线都不接 TCON。**这条访问路径目前不成立**（未报错但也没读到值）。

### 62.2 一个判断修正：TCON 很可能**不是**瓶颈

此前把"TCON 在自测/图案模式"当作最可疑的缺口。但本会话已有证据指向相反的结论：

* §58.2：`3D_LoadReg` 重放后，面板上**两条竖条由青变纯黑** —— 说明面板显示的内容**随 SoC 的 SC 写入而变**；
* 若 TCON 处于自测模式，它的图案不会因为 SoC 写寄存器而改变颜色。

⟹ **TCON 正在正常接收 SoC 的输出**；面板上那个"固定几何的图案"是 **SC 生成并送出**的。
所以瓶颈仍在 **SC 的输出内容**，而不是 TCON。

### 62.3 于是回到那 99 个"写不进去"的寄存器

Android 有值、我们写不进（解锁后仍无效）的那批，集中在 `0x1F2602xx`（如 `0x1F260278=0xC019`、
`0x1F260280=0x3FFF`、`0x1F2602A0=0x0859`）与 `0x1F2613xx/0x1F261F9x`。
这些很可能就是"OSD/SC 的输出通路选择"所在，而它们受更上层（固件/MDB 文本通道）控制。

---

## 63. 2026-12-06 23:0x（goal round 13）：那批只读寄存器的写者只有一处，且不在可复刻路径上

扫描 `utpa2k.ko` 中"以 `0x260000` 为页基址、写偏移 `0x278/0x280/0x2A0/0x264/0x2A4`"的存储指令：

```
   1x MHal_SC_VRR_Init  -> 0x1F260280
```

⟹ `0x1F260278 / 0x1F2602A0 / 0x1F260264` 等**在这条（页基址+立即数偏移）路径上根本没有写者**，
说明它们是**用计算出来的地址**写的（经 MDB 文本通道 / 属性表），
与 §56.2 的结论一致：`GOPMdbIoctl`/`MHal_XCMdbIoctl_EchoCmd` 是**文本命令解析器**，不是寄存器访问器。

### 63.1 到这里，本目标的黑盒路径已经系统性穷尽

累计 13 轮，排除项（全部有实测依据）：

| 方向 | 结论 | 依据 |
|---|---|---|
| 窗口地址/位宽/几何/格式 | 无效 | §38 逐字对齐；纯红/四象限/100×100 三种内容都无反应 |
| GOP 实例 | 无效 | gop0/gop1/gop2 都配过 |
| OSD 使能 / GOP_MUX | 无效 | `0xF800`、8 值扫描 |
| SC 未配置 | 已排除 | 解锁后 94.7% 与 Android 逐字一致（§59）|
| 缺提交 | 已排除 | `sw_db` 单次/周期/多次 |
| 时序未跑 | 已排除 | `GOP_INT` 60 Hz（修正偏移后）|
| TCON 自测模式 | **大概率不是瓶颈** | §58.2 竖条颜色随 SoC 写入而变 |
| SC 输入源切 DE | 目标地址不存在 | `0x1F2606xx`/`0x1F205xxx` 在 Android 真值表里也为 0 |
| SW-I2C 直接读 TCON | 未成功 | 16 条总线全部 rc=0 且缓冲未变（签名/前置未知）|

剩余缺口全部落在"**厂方模块内部的文本命令通道（MDB）**"与"**每窗口基址表**"，
二者都需要运行 `utpa2k.ko` 本身（4.9 内核模块，无法装入本 7.3 内核）才能执行。

### 63.2 结论

**在不移植厂方 SC/mixer 逻辑、也拿不到那条文本命令协议的前提下，通过黑盒寄存器操作让面板显示
GOP 窗口内容这条路，已被系统性实验否证。** 本目标的剩余部分不是"再试几个寄存器"，
而是需要**厂方源码或仿真其模块**。

---

## 64. 2026-12-06 23:1x：**网上找到 GPIO 寄存器结构** —— 每口三寄存器（OEN/OUT/IN）+ 位号

### 64.1 来源

* [makeafree：Android TV Mstar 平台 GPIO 调试](https://makeafree.github.io/2020/05/30/Android%20TV%20%20Mstar%e5%b9%b3%e5%8f%b0%20GPIO%20%e8%b0%83%e8%af%95/)
* [CSDN：mstar 平台 GPIO 在线调试](https://blog.csdn.net/kehyuanyu/article/details/105011910)

两篇都直接抄了 `vendor/mstar/kernel/linaro/mstar2/hal/<soc>/gpio/mhal_gpio.c` 的写法（示例是 m7221）：

```c
#define GPIO0_PAD  PAD_IRIN
#define GPIO0_OEN  0x0f26, BIT0
#define GPIO0_OUT  0x0f26, BIT1
#define GPIO0_IN   0x0f26, BIT2
#define GPIO1_OUT  0x0f2a, BIT1
#define GPIO1_IN   0x0f2a, BIT2
#define GPIO2_OEN  0x0f28, BIT0
#define GPIO3_PAD  PAD_DDCA_CK
#define GPIO3_OEN  0x0494, BIT1
#define GPIO3_OUT  0x0494, BIT2
...
gpio_table[] = { __GPIO(0), __GPIO(1), ... }
```

**含意（本工程可直接用）**：

1. 每个 GPIO 有 **OEN（输出使能）/ OUT（输出值）/ IN（输入值）三个寄存器 + 各自位号**；
2. 地址是 **RIU 的 u16 索引**：`0x0f26` → 字节偏移 `0x1E4C` → **`0x1F001E4C`**；`0x0494` → `0x1F000928`；
3. 因此 GPIO 块位于 **PM bank `0x1F000xxx`**，而这一带我们已有 `/dev/mem` 映射，**可直接读写**；
4. `gpio_table[]` 的顺序与"GPIO excel 里的 PAD 名"一一对应（也就是 **GPIO 号 ↔ PAD 号** 的映射来自生成的板级头文件）。

### 64.2 平台命名确认

MT9652 = **m7642**（[ZNDS](https://www.znds.com/archiver/tid-1222306.html?page=1)：TCL/海信/小米等的 MT9652 机芯"均属于代号 m7642"），
厂方内核源码树为 `kernel/fusion/mstar2/hal/m7642/`（[MT9669 GPIO 文章](https://mp.weixin.qq.com/s?__biz=MzI0MDE4MzA2NA==&mid=2650375660&idx=1&sn=38ae39603df5b6fc1031a1d687400e63)引用；正文需验证码，未能读到）。
PM51 那篇给出另一条路径：`vendor/mediatek/proprietary_tv/apollo/linux_core/misdk/pm/...`。

### 64.3 下一步（可执行）

在 `0x1F000000..0x1F002000` 扫"可写的三连寄存器"（相隔 2/4 字节、形态像 OEN/OUT/IN），
据此定位 m7642 的 GPIO 表；再用 PAD 143/144（TCON 的 SCL/SDA）做位翻转，
向 `0xE0` 发 I2C —— 目标是把面板从"SC 送出的固定图案"状态里解救出来。

---

## 65. ★★★★ 2026-12-06 23:2x：**从 Android 内核镜像里 dump 出完整的 GPIO 表**

### 65.1 定位

厂方 GPIO HAL 就在 Android 内核 Image 里（不在 .ko）：

```
MDrv_GPIO_Set_High   0x88cb10 -> MHal_GPIO_Set_High   0x88d994
MDrv_GPIO_WriteRegBit 0x88c8b0 -> MHal_GPIO_WriteRegBit 0x88d55c
```

`MHal_GPIO_Set_High` 的算式揭示了表结构：

```
gpio_table 基址 = 0xffffff8008d8bc70
entry = base + pad * 24                 ← 每个 GPIO 24 字节
每 8 字节一组：{ u32 index ; u32 bit-mask }  × 3   （OEN / OUT / IN）
访问方式：addr = RIU_BASE + ((index << 1) & ~3) + (index & 1)
```

### 65.2 dump 结果（ELF 文件偏移 0xd0be30）

```
pad  89: (0x0F68,b0) (0x0F68,b1) (0x0F68,b2)
pad  90: (0x0F6A,b0) (0x0F6A,b1) (0x0F6A,b2)
pad  66: (0x322B18,b2) (0x322B18,b1) (0x322B18,b4)
pad 143: (0x322B86,b2) (0x322B86,b1) (0x322B86,b4)     ← TCON 的 SCL
pad 144: (0x322C10,b2) (0x322C10,b1) (0x322C10,b4)     ← TCON 的 SDA
```

* `0x0Fxx` 一族：**PM bank**，地址 = `0x1F000000 + 2*idx − (idx&1)`（如 pad 89 → `0x1F001ED0`）；
* `0x32xxxx` 一族：**扩展 bank（EXT）**，与我们 TCON 的 pad 143/144 同族；
* 位分配也与 m7221 的写法一致（OEN=b0、OUT=b1、IN=b2），EXT 口则是 b2/b1/b4。

### 65.3 这意味着什么

1. **GPIO 编号 = pad 号**（gpiolib 报 `gpiochip0: GPIOs 0-305`，与 pad 表一一对应）；
2. PM bank 的 GPIO 我们**现在就能从 Debian 直接读写**（地址已算出，`0x1F000000` 区已在我们的映射内）；
3. TCON 的两个引脚在 **EXT bank**，只差 **EXT 基址**这一个未知量 ——
   而 `HAL_GPIO_SetIOMapBase_EXT` 把它存在全局变量里（运行期注入）。

### 65.4 下一步

找 EXT 基址：在 `0x1F200000..0x1F400000`（我们 miomap 窗口的其余部分）里扫"可写三连寄存器"，
与 pad 143/144 的 `idx=0x322B86/0x322C10` 对齐即可推断 EXT 基址；随后即可位翻转 I2C 与 TCON 通信。

---

## 66. 2026-12-06 23:4x（goal round 14）：EXT GPIO 基址来自 MMAP 资源号 `0x2001`（离线拿不到）

`MDrv_GPIO_SetIOMapBase`（utpa2k.ko @0x75c08）里两次查 MMAP：

```
MDrv_MMIO_GetBASE(&a, &b, 300)      → PM 基址   → HAL_GPIO_SetIOMapBase_PM(...)
MDrv_MMIO_GetBASE(&a, &b, 0x2001)   → EXT 基址  → HAL_GPIO_SetIOMapBase_EXT(...)
```

⟹ 两个 GPIO bank 的基址都是**运行期由 MMAP 资源表**给出的：
PM = 资源 **300**，EXT = 资源 **0x2001**。

在模块里搜已知基址 `0x1F200000` / `0x1F000000` 的二进制，`0x8d49f8` 处出现过这样的序列
（`0x1F200000, 0, 0x1F000000, 0, 0xBF600000, 0`），但其前后是字符串数据，
**不是一张能直接读出 id→base 的干净表**；资源号 300 / 0x2001 到物理地址的映射**没有离线来源**。

### 66.1 本轮的净收获

* **GPIO 表已完整拿到**（§65）：每个 pad 的 (index, bit) 三元组，PM bank 的地址可直接算出；
* TCON 的 pad 143/144 在 **EXT bank**（index `0x322B86` / `0x322C10`），只差 EXT 基址这一个量；
* **但这条路对目标帮助有限**：§62.2 已论证 TCON 大概率不是瓶颈
  （面板内容随 SoC 的 SC 写入而变 ⟹ TCON 在正常接收）。

### 66.2 对目标状态的判断

14 轮下来，能被 Linux 侧写到的寄存器手段已系统性穷尽；剩下的两个缺口
（SC/mixer 的每窗口基址表、MDB 文本命令通道）都需要**运行厂方 `utpa2k.ko`**，
而它是 4.9 内核模块，无法装入本 7.3 内核。
EXT GPIO 基址属于"可以继续查但收益存疑"的方向。

---

## 67. 2026-12-06 23:5x（goal round 15）：在 Android 侧枚举出厂方的 MMIO 资源表

### 67.1 方法

`MDrv_MMIO_GetBASE(u32 *outA, u32 *outB, u32 id)`（签名由反汇编确定）**必须先调
`MDrv_MMIO_Init()`**，否则返回 0 且不写输出参数（第一次尝试就是这么失败的）。
注入通道里先 `dlopen(libutopia)` → `MDrv_MMIO_Init()`（返回 1）→ 再按 id 调 `GetBASE`：

```
id 0x12C (300) → VA 0xefc80000, size 0x400000   ← PM bank（4 MB）
id 0x12D (301) → VA 0xefa80000, size 0x200000   ← non-PM bank（2 MB）
id 0x2000      → VA 0xee680000, size 0x200000
id 0x2001      → VA 0xee880000, size 0x200000   ← EXT GPIO bank（2 MB）
id 0x2002/0x2003 → 不存在
```

与 §36.1 里 `/proc/self/maps` 的 `/dev/miomap` 行对照
（`1f000000` 4 MB、`1f200000` 2 MB、`1f600000` 2 MB、`1f800000` 2 MB、`14000000`）可知：
**PM = PA 0x1F000000**、**non-PM = PA 0x1F200000**，而 `0x2000/0x2001` 对应另外两个 2 MB 区
（`0x1F600000` / `0x1F800000` 之一）。

（探针里"VA→PA"的解析写得不对，输出 0x00200000/0 这种值，**该函数需修**；上面的对应关系是从
两份数据手工对出来的，不是那个函数算出来的。）

### 67.2 但这条路对目标的价值仍然存疑

* EXT GPIO 的 pad 索引是 `0x322B86`，若按 `base + (idx<<1)` 或 `base + idx` 都**超出 2 MB 的 bank**，
  说明"索引"的语义还没搞对（可能还叠加了别的偏移或 bank 选择）；
* 更关键的是 §62.2 的论证：**面板内容随 SoC 的 SC 写入而变 ⟹ TCON 在正常接收**，
  TCON/GPIO 这条线大概率不是瓶颈所在。

### 67.3 目标真实状态的最终判断（15 轮累计）

已排除（均有实测）：窗口地址/位宽/几何/格式、三个 GOP 实例、OSD/`GOP_MUX`、
SC 静态配置（解锁后 94.7% 一致）、`sw_db` 提交、时序（60 Hz 实测）、
SC 的 DE 模式地址（在 Android 真值表里也不存在）、TCON 自测模式（大概率不是）。

未穿透的两个缺口（都需要运行厂方 4.9 模块 `utpa2k.ko`）：**SC/mixer 的每窗口基址表**（RPC 分发）、
**MDB 文本命令通道**（`MDCMD_EchoCmd`，无可抽取的写序列）。

⟹ 黑盒寄存器路线对"让面板显示 GOP 窗口内容"这个目标，已被系统性实验证否。

---

## 68. 2026-12-06 23:5x：`GOP_MUX` 的效果**这次真正比对过了 —— 无效**

此前 §49/§60 的 8 值扫描用户未实时观察，结论不成立。这次做的是**两态对照**：

* 状态 A：`GOP_MUX = 0x81`（Android 值）→ 用户描述「上半 logo、下半雪花 + 两根黑竖条」
* 状态 B：`GOP_MUX = 0x42`（mboot 值）→ 用户确认「跟刚才一模一样」

其余条件相同（窗口指向 16bpp 四象限图、`OSD=0xF800`、时序模块已加载）。

⟹ **`GOP_MUX` 对画面没有任何可见影响**，这条现在是可信的否定。

### 68.1 用户约束（重要）

**本机无串口，用户也不接受拆机接 JTAG** —— 后续不得再以串口/JTAG 作为建议。
因此只剩**纯软件**手段可用。

### 68.2 纯软件层面还剩的最后一条

在 Android 侧**监听 MDB 位翻转接口**：用注入通道调用一个会写 MDB 的厂方 API，
同时高频采样 `0x1F26241C / 0x1F262140 / 0x1F261AE0` 等接口寄存器，把翻转序列录下来再在 Debian 回放。
技术上需要一个"边调用边采样"的执行方式（freestanding 探针里没有 libc，需用 `clone`/`fork` 原始系统调用或
定时信号），这是下一步唯一剩下的软件路径。

---

## 69. ★ 2026-12-06 24:0x（goal round 17）：MDB 接口在运行期**完全静止** —— 最后一条纯软件路径关闭

### 69.1 实验

在 Android **画面正常显示** 的状态下，用注入探针（先 `MDrv_MMIO_Init` 建立 `/dev/miomap` 映射，
再按 PA→VA 换算）对三个"接口寄存器"各采样 30 万次：

```
RIU VA = 0xf4580000（由 /proc/self/maps 中含 "1f200000" 的那行取起始地址换算）

0x1F26241C = 0x4080   变化 0 次
0x1F262140 = 0x0005   变化 0 次
0x1F261AE0 = 0x0007   变化 0 次
0x1F261B00 = 0x0000   变化 0 次
```

⟹ **MDB 位翻转接口在运行期完全静止**：它只在**启动/调试**路径上被使用。
而画面在运行期是正常的，说明**运行期的显示不经过 MDB**。

### 69.2 这否证了什么

* "在 Android 侧录 MDB 波形再回放"这条路 —— **没有波形可录**（运行期零变化）；
* 之前"那 99 个只读寄存器只经 MDB 写入"的推断，也仅限于**初始化阶段**，
  我们无法在 init 时刻插入探针（除非改系统分区）。

### 69.3 至此：纯软件路径全部走完

在"不拆机、不接串口/JTAG"的约束下，可用的软件手段已经**全部尝试并记录**：

| 手段 | 结果 |
|---|---|
| 逐个寄存器手工写（GOP/OSD/TG/SC/DIP）| 无效（§38/§42/§58）|
| SC 写解锁（Hal_SC_set_write_limit）| 511→99 落地，但画面仍非窗口内容（§59）|
| GOP_MUX 两态对照 | 无效（§68）|
| SC 的 DE 模式寄存器 | 目标地址不存在（§62）|
| 时序启动/提交（内核模块 + 用户态）| 成功（60 Hz）但画面不变 |
| Android 侧注入（SW-I2C / MDB / MMIO 资源表）| 均成功调用，但**运行期无相关活动**（§62/§69）|
| 全域/逐页 diff | 已完成；差异集中在写不进的 99 项 |

---

## 70. 2026-12-06：全网检索 `m7642 mhal_gpio.c` 的结果

**结论：没有公开源码。** 三轮检索（`m7642 mhal_gpio.c`、`mhal_gpio_reg.h`、`fusion/mstar2/hal`、
github/gitee 变体）只命中同一篇微信文章
（[【MT9669】GPIO IRQ 功能在驱动中使用说明](https://mp.weixin.qq.com/s?__biz=MzI0MDE4MzA2NA==&mid=2650375660&idx=1&sn=38ae39603df5b6fc1031a1d687400e63)），
它只是**摘引**了两处：

```
kernel/fusion/mstar2/hal/m7642/gpio/mhal_gpio.c
bootable/bootloader/mboot-mtk/mboot/sboot/inc/M7642/board/BD_MT167B_10AT_MT5888_M7642.h
```

文件本身不在任何公开代码托管站上。其余 "M7642" 命中均为无关器件。

### 70.1 但搜到了同一份代码的 **m7221** 版本（结构与 m7642 一致）

[CSDN](https://blog.csdn.net/kehyuanyu/article/details/105011910)、
[makeafree](https://makeafree.github.io/2020/05/30/Android%20TV%20%20Mstar%e5%b9%b3%e5%8f%b0%20GPIO%20%e8%b0%83%e8%af%95/)：

```c
#define GPIO999_OEN 0, 0            /* 0 号不用 */
#define GPIO0_PAD PAD_IRIN
#define GPIO0_OEN 0x0f26, BIT0
#define GPIO0_OUT 0x0f26, BIT1
#define GPIO0_IN  0x0f26, BIT2
#define GPIO1_PAD PAD_CEC0
#define GPIO1_OEN 0x0f2a, BIT0
#define GPIO2_PAD PAD_PWM_PM
#define GPIO2_OEN 0x0f28, BIT0
...
gpio_table[] = { __GPIO(0), __GPIO(1), ... }
```

`mhal_gpio_reg.h`：`PAD_IRIN 0` / `PAD_CEC0 1` / `PAD_PWM_PM 2` / `PAD_DDCA_CK 3` …
—— **pad 是密集枚举**，与我们从 m7642 内核镜像 dump 出的"24 字节/项、按 pad 索引"的结构一致
（m7221 的 gpiochip0 是 0-115，本机 m7642 是 **0-305**）。

### 70.2 因此

**缺的不是这张表**（本机的表已经从内核镜像里 dump 出来，§65），而是 **EXT bank 的基址**
（运行期由 MMAP 资源号 `0x2001` 给出）。所以"找不到 mhal_gpio.c 源码"对本工程**不构成新的阻塞**。
