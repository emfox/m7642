# 写屏的确切方法：GOP 窗口（寄存器级，2026-12-06）

> 这份文档回答一个此前一直没答上的问题：**往哪写、写什么寄存器，屏幕才会变**。
> 结论不是猜的，而是从**厂方源码的寄存器表** + **Android 运行态 dump（显示正常）** 对齐出来的。

## 1. GOP 寄存器基址（终于确定）

厂方源码 `hal/m7322/gflip/mhal_gflip_reg.h`：

```c
#define RIU_MAP          (mstar_pm_base + 0x200000)   /* 物理 0x1F200000 */
#define RIU              ((unsigned short volatile *) RIU_MAP)
#define REG_GOP_BASE     (0x20200)
#define GOP_DIR_REG(addr, regbase)  RIU[(addr<<1) + regbase]
#define GOP_REG(addr, bk)           GOP_DIR_REG(addr, REG_GOP_BASE + (bk<<8))
```

展开成物理地址：

```
GOP_REG(off, bank) = 0x1F200000 + 2*(2*off + 0x20200 + 256*bank)
                   = 0x1F240400 + bank*0x200 + off*4
```

⟹ **我们一直读的 `0x1f240000` 块就是 GOP**（`+0x400` 起是 bank0 的寄存器），
这解释了为什么在 mboot 的字面量里搜不到它 —— 它是 `RIU_BASE + 0x20200` 算出来的。
（顺带纠正：`0x1f204000` 是 **EMAC**，不是显示，见 `notes/emmc-speed.md`。）

## 2. 每个窗口（GWIN）的寄存器（`mhal_graphic_reg.h`，stride = `0x20`）

| off | 名称 | 含义 |
|---|---|---|
| `0x00 + 0x20*w` | `GWIN_CTRL0` | bit0 = **ENABLE**；bit1..3 = **DST** 平面选择 |
| `0x01` / `0x02` | `DRAM_RBLK_L` / `_H` | **扫描地址低 16 / 高 16 位** |
| `0x04` / `0x05` | `HSTR` / `HEND` | 水平起点 / 终点（像素）|
| `0x06` / `0x08` | `VSTR` / `VEND` | 垂直起点 / 终点（行）|
| `0x09` | `DRAM_RBLK_HSIZE` | 行跨距（像素）|
| `0x10` / `0x11` | `DRAM_RBLK_SIZE_L/H` | 缓冲大小（字节，低/高 16 位）|
| `0x0A` | `ALPHA01` | 透明度 |
| `0x14` / `0x15` | `HVSTOP_L/H` | 窗口底部停止位置 |

全局（bank0，不在窗口 stride 里）：

| off | 名称 |
|---|---|
| `0x30` / `0x31` | `STRCH_HSZ` / `STRCH_VSZ` |
| `0x32` / `0x34` | `HSTR` / `VSTR`（全局）|
| `0x35` / `0x36` | `HSTRCH` / `VSTRCH` |

## 3. 三种状态对照（同一套寄存器，三种结果）

| 寄存器 | **Android（显示正常）** | **我们的 recovery 路**（半 logo 旧帧）| **我们的 boot 路**（完整 logo）|
|---|---|---|---|
| GWIN4 ctrl | `0x4051`（**enable**）| `0x0091`（**enable**）| 0（**未配置**）|
| GWIN4 addr | **`0x30244040` 一类（`0x30244000`）** | **`0x24E00000`** = `MI_BOOTLOGO_BUF_ADR` | 0 |
| GWIN4 H | 0 .. **1920** | – | – |
| GWIN4 V | 0 .. **1080** | – | – |
| GWIN4 pitch | **1920** | – | – |
| GWIN4 size | **`0x007E9000`** = 1920×1080×4 | – | – |
| 全局 STRCH | `0x3c0` / `0x438` / HSTRCH `0x800` | – | `0x168`/`0x240`/`0x1000` |

⟹ **`GWIN4` 就是主显示平面**。Android 把整块 1080p 显存（`0x30244000`）挂在这个窗口上；
我们的 recovery 路上，mboot 把 **logo 缓冲 `0x24E00000`** 挂上去了 —— 所以那里显示的是 logo。

## 4. 这就解释了此前全部失败

| 之前的实验 | 为什么无效 |
|---|---|
| 往 `0x2d100000` 填白（simplefb 的地址）| 没有任何窗口指向它 ✗ |
| boot 路把 simplefb 指到 `0x24e00000` | boot 路上 **GWIN4 未配置**（地址是 0）✗ |
| 认为"面板是冻结帧" | 其实 GWIN4 **在 recovery 路上是开着的**，指的就是 logo 缓冲 |

## 5. 写屏的两条确切路径

### A. 最简单的验证（不需要写任何驱动）

把 `simple-framebuffer` 指到 **`0x24E00000`**，并且**走 recovery 路**启动
（那条路上 GWIN4 已经开在这个地址上）：

```dts
reserved-memory {
    bootlogo: bootlogo@24e00000 { reg = <0x0 0x24e00000 0x0 0x1000000>; no-map; };
};
chosen {
    framebuffer@24e00000 {
        compatible = "simple-framebuffer";
        memory-region = <&bootlogo>;
        width = <1920>; height = <1080>; stride = <7680>;
        format = "a8r8g8b8";
    };
};
```

fbcon 的文字应当**直接出现在屏幕上**（这正是之前在 boot 路上试过、却因为 GWIN4 未配置而失败的那件事）。

### B. 正规驱动（最终形态）

按第 2 节的表，把 `GWIN4` 指到内核自己的 framebuffer，并抄 Android 已验证的那组值：

```
ctrl   = 0x4051            /* enable + DST 平面 + 格式位，取自 Android 运行态 */
RBLK_L = fb_pa & 0xffff
RBLK_H = (fb_pa >> 16) & 0xffff
HSTR/HEND = 0 / 1920
VSTR/VEND = 0 / 1080
HSIZE  = 1920              /* pitch，像素 */
SIZE_L/H = 0x7E9000 拆低/高 16 位
```

之后每次"上屏"只需改 `RBLK_L/H`（双缓冲时交替两个地址）。

## 6. 下一步（按成本排）

1. **验证 A**（一次 recovery 路上机）：改 DTS + 上电，屏幕应出现 fbcon 文字。
   这是唯一还差的"眼见为实"环节。
2. 若 A 成立，把"窗口配置"做成正式驱动（DRM 或 fbdev，DT 描述 GOP 基址/窗口号），
   不再依赖 mboot 留下的状态。
3. 若 A 不成立（文字仍不出现），则说明**面板/TCON 没在刷新**，需要面板初始化
   —— 那时再走 `notes/display-init.md` §11.5 的三条路。

## 7. 2026-12-06 实测：把 fbcon 写进"正在被扫的那块"，并发现**窗口是 16 位/像素**

按 §5 的 A 路径改 DTS（`framebuffer@24e00000`，先 32bpp 再 16bpp），走 recovery 路上机：

### 7.1 GOP 窗口现场（decode 自 `/tmp/mmio-dump 0x1f240400 0x400`）

```
GWIN4: ctrl=0x0091 (ENABLE)  addr=0x24E00000
       H 0..1920  V 0..1080  pitch=1920  size=0x3F4800
```

`size = 0x3F4800 = 4,147,200 = 1920 × 1080 × **2**` ⟹ **这个窗口按 2 字节/像素扫**。
Android 的运行态是 `size=0x007E9000 = ×4`（32bpp），两者不同。

⚡ **这解释了历史上所有"颜色不对/只有低 16 位/判读反向"的现象**：不是面板取低 16 位，
而是**窗口按 16bpp 在扫，我们却按 32bpp 写**。当年的结论方向是对的，机理是错的。

### 7.2 对齐之后：fbcon 的字确实进了被扫的缓冲

DTS 改成与窗口一致的 `format = "r5g6b5"`、`stride = <3840>` 之后：

```
$ cat /sys/class/graphics/fb0/{virtual_size,stride,bits_per_pixel}
1920,1080   3840   16
$ 读 0x24e00000 前 1 MiB 的像素分布
  0x0000  95.73%    0xad55  4.27%      ← 0xAD55 = RGB565 浅灰，即 fbcon 的字
```

⟹ **"用户看见的那块"里现在装的就是我们的控制台文字**（格式、步长、地址三者一致）。

### 7.3 但引擎是静止的：两次 dump 相隔 0.5 s **逐字节相同**

GOP 寄存器（0x1f240400 起 4 KB）没有帧计数/VSYNC 在走 ⟹ **扫描引擎没在推进**，
面板显示的是最后一帧（这与"半 logo 停住"一致）。

⟹ 还差两件事，都在引擎/输出侧：

1. **提交/翻转**：厂方用 `REG_GOP_BANK_SEL(0x7f)` 的 `GOP_FWR`(bit9) 打一拍来让新的窗口配置生效
   （`mhal_gflip.c:620-623` 就是 `|= GOP_FWR; &= ~GOP_FWR;`）；
2. **TCON/输出使能**：这棵厂方树里没有 TCON 驱动（`drv/`、`hal/` 都没有），
   说明面板时序/输出一直是 bootloader 的职责 —— 这也解释了 boot 路（mboot 画 logo）与
   recovery 路（静止帧）的差别。

### 7.4 下一步（不需要屏幕也能做）

* **B1**：在驱动里加一个"设置 GWIN4 → 打 `GOP_FWR` 一拍"的最小路径，
  改完立刻读回 `REG_GOP_BANK_SEL` 的 `GOP1G_WR_ACK`/`GOP2G_WR_ACK`（厂方就是等这个 ack），
  **用 ack 位当判据**，不依赖眼睛；
* **B2**：若 ack 正常但屏幕仍不亮，则问题必然在 TCON/面板输出侧 —— 那时再走面板初始化
  （`notes/display-init.md` §11.5）。

## 8. 2026-12-06 06:2x–06:4x：三条路的现场结论（含用户目视）

| 启动路 | 屏幕（用户目视） | GOP 状态 | 我们的 fb |
|---|---|---|---|
| recovery | **半 logo + 雪花**（旧帧）| 某窗口 ctrl=`0x0091`（开）addr=`0x24e00000` size=`0x3F4800`（16bpp）| 指向 `0x24e00000`，16bpp ✓ |
| boot（boot 槽）| **完整 logo** | 同上（GOP2 WIN4：ctrl `0x0091`、addr `0x24e00000`、1920×1080、pitch 1920）| 同上 ✓ |

**两条路上的窗口配置、格式、地址都和我们的 framebuffer 一致**，而屏幕上始终是
"mboot 画的那张图"——无论我们往那块缓冲里写什么。

### 8.1 由此定下的结论

1. **数据链路（地址/步长/格式/窗口使能）已经全部对上** ✓ ——
   这条以前从没有同时成立过；
2. **但面板显示的不是刷新后的内容**：
   * recovery 路 = 静止旧帧；
   * boot 路 = mboot 画完之后不再变化（我们的 fbcon 文字没出现）；
3. ⟹ 缺的是**显示引擎/TCON 的"出帧"这一环**，不是 framebuffer 描述本身。
   （`GOP_FWR` 提交脉冲打进去，`BANK_SEL` 的 ack 位**没有任何回应** —— 说明窗口写入没有被引擎确认。）

### 8.2 一个可直接判定的实验（需要一次目视）

**逐个关掉候选窗口，看画面消失与否**，就能确定"屏幕上那张图到底属于哪个 (GOP, WIN)"：

```
/tmp/gop-show --off <gop> <win>     # 只清 ctrl 的 bit0（ENABLE）
```

* 关掉哪个之后 logo 消失 ⟹ **那就是显示中的平面**（后面所有工作只针对它）；
* 全都关掉画面也不变 ⟹ 那张图不是 GOP 平面出的（可能是视频平面/VDI，或面板自持帧）。

这条实验只动显示窗口的使能位，不碰时钟/PLL/pad，风险最小。

## 9. 07:0x —— ★ 找到厂方的"引擎启动 + 提交"序列（并纠正我自己的两个错误）

`hal/m7322/graphic/mhal_graphic.c` 里 `_HAL_GOP_Init()` 与 `_HAL_GOP_UpdateReg()` 说明了一切：

```c
/* 每个 GOP 实例的全局控制寄存器（bank 偏移 = _HAL_GOP_GetBnkOfstByGop(gop)） */
GOP_4G_CTRL0 : 清 bit0（rst）、清 bit1|bit2（H/V sync reserve）
               **置 bit14**（VFDE 低时屏蔽 Hsync）
               **置 bit10 = Enable RGB output**        ← 输出使能
GOP_4G_CTRL1 = 0x4100        /* REGDMA interval */
GOP_4G_RATE  = 0x0018
GOP_4G_BW    = burst 32 / FIFO 阈值 3/4
GOP_4G_OLDADDR : 暂时关掉 GOP 时钟动态门控（避免 palette 更新问题）

/* 窗口使能 */
GOP_4G_CTRL0 |= BIT11        /* 透明色使能 */
GOP_4G_GWIN0_CTRL(win) bit0 = 1

/* ★ 提交（关键！不是 bit9）*/
GOP_BAK_SEL：GOP0→bit12、GOP1→bit13、**GOP2→bit14**、GOP3→bit15、GOP4→bit4
             写 1 到对应位即"提交这一帧"，之后再写 0
```

### 9.1 纠正我自己的两个错误（都能解释之前的"没反应"）

1. 我先前用的是 `BANK_SEL` 的 **bit9 (`GOP_FWR`)** —— 那是另一条路径；
   这条路径是**每个 GOP 一位**的提交位。**没有正确提交，窗口写入根本不会生效**，
   这正是"关掉窗口画面却没变"的真实原因（不是"那张图不是 GOP"）；
2. 我只改窗口 CTRL，没有做 `CTRL0 bit10 = Enable RGB output` 与窗口级 `BIT11` ⟹
   即使提交了，输出也没开。

### 9.2 下一步（明确的三步，一次上机就能判定）

对目标 GOP 实例（先试 **GOP2**，因为它的 WIN4 地址就是 `0x24e00000`）：

1. `CTRL0 |= (1<<10)|(1<<14)`、`CTRL1=0x4100`、`BW` 按上面设；
2. 窗口 WIN4：addr=`0x24e00000`、pitch=1920、H 0..1920、V 0..1080、size=`0x3F4800`、CTRL bit0=1、CTRL0 bit11=1；
3. **提交**：`GOP_BAK_SEL = (1<<14)` → 读回 ack（bit14 应自清/置 ack）→ 再写 0。

判据**不需要眼睛**：提交后读 `GOP_BAK_SEL` 的 ack 位（厂方就是等这个）。
若 ack 正常而屏幕仍不动，才需要转面板/TCON 初始化。

## 10. ★★★ 07:3x —— **引擎被成功命令了：屏幕真的变了**（第一次）

按 §9.2 的三步对 **GOP2 / WIN4** 执行（`tools/host/gop-show --gop 2 --addr 0x24e00000 --ctrl 0x4051`）：

* 提交后 `GOP_BAK_SEL` 读回 **`0x4000`（bit14 = ack）** —— 引擎确认了这次帧写入；
* **用户目视**：屏幕从"半 logo + 雪花"变成
  **"上半：绿底、错位的 logo；下半：黑粉相间的竖条纹"**。

⟹ **这是整条显示线第一次由我们的写入改变了画面** ——
说明 `0x24e00000` 这块缓冲**确实是面板在显示的那块**，窗口配置与提交路径也是对的。

### 10.1 但画面是"错位 + 竖条"，且只变一次

| 现象 | 推断 |
|---|---|
| 绿底/黑粉相间竖条、内容错位 | 格式或 pitch 单位仍不匹配（见下） |
| 改回 32bpp 再提交，屏幕**不再变化** | 引擎只"放行"了一次；之后不再产帧（TCON/VSYNC 侧没在跑） |
| 冷启动后仍是这张错位图 | 面板保持最后一帧（和之前"半 logo"一样的性质）|

**pitch 的单位很可能是"16 位字"而不是像素**：
`pitch=1920` → 3840 字节/行 ⟹ 正好是 **16bpp 的步长**；
而窗口 `size=0x3F4800 = 1920*1080*2` 也印证 16bpp。
所以 16bpp 的 framebuffer 才是与 mboot 配置一致的那一版
（第一次实验用的是 16bpp，画面确实变了；改 32bpp 后无变化是被"不产帧"掩盖的）。

### 10.2 下一步（已经非常具体）

1. **恢复 16bpp**（`stride=3840`、`r5g6b6`/`r5g6b5`），并核对窗口 `pitch` 的单位假设；
2. **每次提交前把 `size` 写对**（`0x3F4800`）—— 我们的写入没有生效（读回仍是 0），
   说明 `size` 寄存器的偏移或写序还需确认；
3. **让引擎持续产帧**：单次提交能出图、之后停住，几乎肯定是 **TCON/输出侧没有 VSYNC**。
   这一步要么在 mboot 的 boot 路上继承（boot 槽启动时 mboot 会让面板出帧），
   要么自己初始化 TCON（`notes/display-init.md` §11.5）。

## 11. 07:5x —— 提交位会"认实例"：ack 只对**活着的那个 GOP 实例**生效

连续三次同参数提交，差别只在提交位：

| 提交位（`GOP_BAK_SEL`）| 读回 | 屏幕 |
|---|---|---|
| bit14（第一次，16bpp 那次）| **`0x4000` = 置位（ack）** | **变了**（绿底错位 + 黑粉竖条）|
| bit13（我按"bank7=gop1"改的）| `0x2000` = 置位 | 没变 |
| bit14（再试）| **`0x2000`（bit14 没置）** | 没变 |

⟹ **commit 位只有在对应实例真的被时钟/使能时才会置位**；
一次上电里哪些实例是"活的"并不固定（与 mboot 当时的配置有关）。

### 11.1 因此正确的做法是"先问后打"，不要假设实例号

```sh
# 每次上电先看哪个实例会 ack：
/tmp/gop-show --gop N --win 0 --addr 0x24e00000 --ctrl 0x4051   # N = 0..4
# 读回 BANK_SEL 里对应的位是否置位；置位的那一个就是活实例
```

### 11.2 已经确定的部分（可以写进驱动）

1. 窗口寄存器在 **`bank = OFST+1`**（`GOP_4G_GWIN0_CTRL()` 就是 `GOP_REG(OFST+1, …)`），
   全局寄存器在 **`bank = OFST`**；实例偏移 `4G=0, 2G=3, 1G=6, 1GX=9, DW=12`；
2. 窗口 stride `0x20`：`0x00` CTRL(bit0 使能)、`0x01/0x02` 地址低/高、`0x04/0x05` HSTR/HEND、
   `0x06/0x08` VSTR/VEND、`0x09` pitch、`0x10/0x11` size；
3. 引擎使能：全局 `CTRL0` 的 **bit10（Enable RGB output）** 与 bit14；窗口级 `CTRL0` bit11；
4. 提交：`GOP_BAK_SEL` 每实例一位（GOP0..4 = bit12/13/14/15/4），**只有活实例会置位**；
5. 已经用一次真实提交**改变过屏幕**（这是个已证事实），画面内容是"我们的缓冲被错误格式解析"
   ⟹ 地址/窗口/提交这条链路是通的。

### 11.3 下一轮（明确）

1. 每次上电先扫 0..4，用 ack 位找出活实例（上面那段），再对它做配置+提交；
2. 活实例定下来之后，再解决格式：`pitch` 很可能以 16 位字为单位（`1920 → 3840 字节`），
   窗口 `size=0x3F4800=1920*1080*2` 也指向 16bpp；用 16bpp framebuffer + 正确 ctrl 再试；
3. 若仍只出一次图 ⟹ 转 TCON/输出侧（`notes/display-init.md` §11.5）。

## 12. 08:1x —— 实例扫描结果 + 结论：**引擎只放了一帧，缺的是 TCON**

按 §11.3 扫 0..4（每次都对窗口提交一次，看 `BANK_SEL` 哪些位置位）：

```
gop0 -> BANK_SEL=0x3000   (bit12+13)
gop1 -> 0x3000            (不变)
gop2 -> 0x7000            (bit14 也置上)
gop3 -> 0x0000            (被清)
gop4 -> 0x3000            (bit4 未置)
```

⟹ **实例 0/1/2 的提交位都会锁存**，所以"ack 置位"并不能区分哪个是显示中的实例；
而**同一次上电里再提交，屏幕不再变化** ⟹
**引擎在"输出使能"那一刻把当前缓冲刷了一帧，之后就停住了。**

### 12.1 结论链（现在已经闭合）

1. 地址、窗口、pitch、使能、提交 —— 全部对过，并且**真的改变过一次屏幕** ✓
2. 之后不再刷新 ⟹ 缺的是**持续扫描/输出**这一环，也就是 **TCON/面板输出**；
3. **mboot 里有面板驱动**：`_MDrv_PNL_Init_LPLL`、`_MDrv_PNL_Init_Output_Dclk`、
   `MDrv_PNL_Update_Ini_Para`、`MDrv_PNL_SetPanelType`、`MDrv_PNL_SetSSC`
   （mboot dump 的字符串表里就在 `0x2529xx` 一带）—— 说明这套初始化是**存在的**，
   只是它只在 boot 路（画 logo 之前）跑过，交棒给内核前又把输出停了。

### 12.2 下一步（两条，按成本）

* **A（推荐先做）**：从 `mboot.asm` 里把 `_MDrv_PNL_Init_Output_Dclk` / `MDrv_PNL_Update_Ini_Para`
  的调用链与写序列抠出来；它们**就在我们手里那份 5 MB dump 里**，不需要板子；
* **B**：退回到 vendor 4.9 的 `mstar2/drv/graphic` 里找 TCON 启动（这棵树里没有 TCON 驱动，
  只有 GOP），所以 A 更靠谱。

拿到面板初始化序列之后，"写屏"就变成：**初始化 TCON → 配 GOP 窗口 → 提交 → 持续刷新**。

## 13. 08:2x —— 面板/TCON 的证据来源盘点（下一步只差"地址映射"）

| 来源 | 有什么 | 能不能直接用 |
|---|---|---|
| `mboot-part-full-2026-11-17.bin` | `_MDrv_PNL_Init_LPLL`、`_MDrv_PNL_Init_Output_Dclk`、`MDrv_PNL_Update_Ini_Para`、`MDrv_PNL_SetPanelType`、`MDrv_PNL_SetSSC` 的**名字**（字符串表 `0x2529xx`）| 只有名字，反汇编里**没有按名引用**（调试打印被裁掉）⟹ 要按"写寄存器序列"反推 |
| 本机 `kernel_mstar-main`（M7322 通用树）| GOP/MIU/EMAC 等；**没有 TCON/PNL 驱动** | ✗ |
| `mt9653` GPL（M7332，已按需抓取）| `video_pnl/mtk_tv_drm_video_panel.c`：`_mtk_tgen_init()`（legacy 模式 / 软复位 / `tgen_video_en=1`）、`mtk_render_output_en()`（按 `E_FHD_60HZ` 写 `output_conf_ch07_ch00=0x0440`）、`mtk_render_cfg_crtc()` | **序列可以抄，地址是 M7332 的** ⟹ 需要 M7642 的寄存器映射 |

### 13.1 结论

现在"写屏"这件事被拆成了两半：

* **前半（GOP 侧）**：已打通，并且**真的出过一帧**（§10）；
* **后半（TCON/面板输出）**：序列有了（M7332 的 `_mtk_tgen_init` + `mtk_render_output_en`），
  缺的是把这些 `reg_*` 名映射到 M7642 的实际偏移。

### 13.2 下一步的三条具体路径

1. **从 mboot 反汇编里找 TCON 写序列**：搜 `tgen`/`output_conf` 对应的**常量地址**
   （mboot 用的是 M7642 的真地址），比映射 M7332 的名字更可靠；
2. **用 M7332 的序列 + 试错定位 M7642 偏移**：在 XC/TCON 窗口附近按 0x100 步进扫，
   用"写完读回是否变化"当判据（风险：盲写，需要一次一个寄存器）；
3. **等一次 boot 路的机会**：boot 路 mboot 会跑完整面板初始化（屏幕出完整 logo），
   若那时我们的 kernel 能把 GOP 窗口抢过来（而不是被 mboot 停掉），就能绕过 TCON 移植。

## 14. ★ 08:3x —— 决定性实验：**面板在两路上都不刷新**

把 mboot 的 logo 缓冲 `0x24e00000`（8 MB，当前 DTS 已按 `bootlogo` 保留，用户态写安全）
整块填成白色（`mem-fill 0x24e00000 0x7e9000 0xff`，**回读确认已写入**）：

**屏幕没有变化。**

⟹ 之前所有"填了没反应"的实验至此有了统一解释：

| 结论 | 证据 |
|---|---|
| 面板显示的是**mboot 画完就留下的静止帧** | 两路都如此；填对应缓冲无反应 |
| 引擎/TCON **在交棒后不再出帧** | GOP 寄存器随时间不变；`GOP_FWR`/commit 之后只"闪"过一帧（§10）|
| 写屏前半段（地址/窗口/格式/提交）**已经全部正确** | §10 那次真实画面变化 + 寄存器读回 |

所以显示这条线的**唯一剩余工作**是：**自己把 TCON/面板输出启动起来**
（mboot 的 `_MDrv_PNL_Init_*` 序列，或 mt9653 的 `_mtk_tgen_init` + `mtk_render_output_en`，
都需要先映射到 M7642 的寄存器地址 —— 见 §13.2 的三条路径）。

在此之前，**任何"往某块内存涂色看屏幕"的实验都不可读** —— 这条 n 次踩过的坑，现在是硬结论。

## 15. 08:4x —— 静态线索耗尽点（记下来，避免下一轮重复挖）

| 尝试 | 结果 |
|---|---|
| `XC_REG_DIRECT_BASE=0x30000` → 物理 `0x1f260000` 读一页 | 有内容（209 非零字节）但**没有** 1920/1080/960 这类时序常量 ⟹ 不是面板时序块，或时序以别的编码存放 |
| mboot 反汇编里找 `#0x780` / `#0x438` 立即数 | **零命中** ⟹ 面板时序来自**配置文件**（`tcon_*.bin` / `tcon_type_extend=ST6451D02-5`），不是常量 |

⟹ 结论：**面板/TCON 的初始化数据不在 mboot 的代码常量里，而在 `/vendor/tvconfig/config/tcon/tcon_183/*.bin`**
（`pmu_path` / `gamma_path` 已在 env 里给出）。所以路线应该是：

1. 从 tvconfig 分区取出 `tcon_*.bin`、`tcon_pmu.bin`、`tcon_p_gamma.bin`（设备上可读）；
2. 找它们的**写入目的寄存器**：这一类 bin 在厂方流程里由 `MDrv_PNL_Update_Ini_Para` 解析后写进 TCON 寄存器；
3. 结合 mt9653 的 `_mtk_tgen_init` 序列（legacy 模式/软复位/tgen_video_en），把"M7642 的 TCON 基址"先定出来
   （可用"写一个已知值再读回"的方式在候选窗口里二分，而不必盲扫）。

**当前状态（本轮到此为止是自然边界）**：GOP 侧全部打通并有实物证据（一帧真实画面变化）；
面板/输出侧缺一份 M7642 的 TCON 初始化，数据源已定位到 tvconfig 的 tcon bin。

## 16. 08:5x —— ★ 拿到本机面板/TCON 的**初始化数据本体**

从 Debian 侧挂载 `tvconfig`（`/dev/mmcblk0p5`，即 Android 的 `/vendor/tvconfig`）后：

| 文件 | 大小 | 说明 |
|---|---|---|
| `/config/tcon/TCON183.bin` | **13,799 B** | **本面板的 TCON 初始化表**（表头 `03 04 00 86 6a 57 c7 35`，偏移 `0x40` 处有 `"TCL"`，`0x80` 起是 8 字节记录表）|
| `/config/tcon/tcon_183/tcon_pmu.bin` | 90 B | 面板 PMU 参数（env 的 `pmu_path`）|
| `/config/tcon/tcon_183/tcon_p_gamma.bin` | 90 B | 面板 gamma 参数（env 的 `gamma_path`）；**与 PMU 那份逐字节相同** |

两份 90 字节文件开头是 `48 1a a4 00 2b 23 fc 66 7b 34 32 00 14 14 0b 0b 3f 93 f3 36 …`，
像**面板时序/电源结构体**而不是寄存器脚本；真正的大表是 `TCON183.bin`。

已归档到仓库：`Documentation/mstar/m7642/reference/tcon/`（`TCON183.bin` +
`tcon_183_pmu_and_gamma.bin`）。

### 16.1 这解决了什么

之前卡在"面板初始化序列从哪来"——现在答案很明确：**数据在设备上，而且我们取到了**。
`mboot` 里的 `MDrv_PNL_Update_Ini_Para` 就是这份 8 字节记录表的解析器：
它把每条记录写进 TCON 寄存器。所以剩下的工作变成两件**可做**的事：

1. **解码记录格式**（8 字节/条，从 `0x80` 起）：需要从 mboot 反汇编里定位
   `MDrv_PNL_Update_Ini_Para` 的循环体（它一定读一个 base + 每条 8 字节）；
2. **定位 TCON 寄存器基址**：记录里的第一个字段很像**寄存器偏移**，
   一旦解析出几条（例如与 1920/1080 相关的），就能反推 base（与已知值对照）。

### 16.2 下一步

* 用 `objdump` 找 mboot 里解析这块数据的循环（搜索"每次读 8 字节、写 16 位寄存器"的模式）；
* 与 `TCON183.bin` 的记录逐条对表，得到 (offset → value) 序列；
* 有了序列 + 基址，就能按 mt9653 的 `_mtk_tgen_init` 顺序真正启动 TCON。

## 17. 09:0x —— `TCON183.bin` 的结构（初读）

（注意：`od -Ad` 的偏移是**十进制**，容易看错一个量级；这里都换算成十六进制。）

```
0x00-0x0F : 03 04 00 86 6a 57 c7 35 00 …     头（版本/校验/尺寸一类）
0x10-0x3F : 全 0（其中 0x1C-0x1F 是 ff ff ff ff）
0x40-0x4F : "TCL" + 0 填充                    厂商标识
0x50 起   : 规整的 8 字节记录表：
            00 0f 03 00 86 01 00 00
            01 5a 02 00 e0 13 00 00
            02 04 00 00 fc 21 00 00
            03 f9 00 00 14 22 00 00
            04 00 00 00 00 00 00 00
            05 09 00 0a ea 27 00 00
            …（文件共 13,799 字节，后面还有大段数据）
```

按 `{u16 idx, u16 ?, u32 value}` 读，前几条是
`idx 0..5` + 值 `0x186 / 0x13e0 / 0x21fc / 0x2214 / 0 / 0x27ea` —— 这些**量级像文件内偏移或表地址**，
不像寄存器值，说明 0x50 这张表是"索引 → 子表偏移"，真正的寄存器序列在更后面。

### 17.1 直接解码这条路需要厂方解析器

`MDrv_PNL_Update_Ini_Para`（mboot 里只在字符串表出现）与厂方内核里的 `MDrv_PNL_*` 解析同一格式；
我们手上**没有**那份源码（mt9653 只抓了 4 个 .c，且是 DRM 层的 `_mtk_load_lpll_tbl` 一类）。

### 17.2 因此下一步有两条，都不需要盲写寄存器

1. **把 mt9653 的 `video_pnl` 整目录抓全**（含它自己的 ini/tcon 解析函数），照着改格式读；
2. **或**在 mboot 反汇编里找"读这块数据、每次推进 8 字节、写 16 位寄存器"的循环
   （用 `TCON183.bin` 的字节特征做交叉验证：循环里应出现 `+8` 与 2 字节写）。

### 17.3 到本轮为止，显示线的完整账本

| 环节 | 状态 |
|---|---|
| 显存地址 / 窗口 / pitch / 格式 / 提交 | ✅ 全打通，并**真实出过一帧**（§10）|
| 引擎使能位（CTRL0 bit10/14、窗口 bit11）| ✅ 已知 |
| 面板/TCON 输出 | ❌ 未启动 —— **数据已拿到**（`reference/tcon/TCON183.bin`），缺解析器 |
| 面板在两路上都不刷新 | ✅ 已用"填白 8 MB 无反应"证实（§14）|

## 18. 09:2x —— 解析器在手上所有源码里都**不存在**（结论）

| 来源 | 有 `drivers/mstar2`（TCON/PNL 解析器所在层）吗 |
|---|---|
| 本机 `kernel_mstar-main`（M7322 通用树）| 有 `drivers/mstar2`，但**只有 GOP/graphic，没有 TCON/PNL** |
| mt9653 GPL（M7332，GitHub）| **完全没有** `drivers/mstar2`（已迁到 MTK DRM 栈）；`video_pnl/` 只有 2 个文件，无 bin 解析器 |
| mboot dump（M7642）| 有 `_MDrv_PNL_Update_Ini_Para` 等**名字**，无源码 |

⟹ **`TCON183.bin` 的解析器只能在 mboot 的代码里反推**（这是唯一持有 M7642 真地址的地方）。

### 18.1 反推的入口（具体到可执行）

1. `TCON183.bin` 会被 mboot 读进内存（它自己就是 mboot 的输入），
   所以先在 mboot 反汇编里找**"读 8 字节、写 16 位寄存器、指针 +8"**的循环；
2. 用文件特征交叉验证：`0x40` 处的 `"TCL"` 字面量、以及 `0x50` 起那条
   `{u16 idx, u16 ?, u32 value}` 表；
3. 一旦定位到这个循环，就能得到 (寄存器偏移, 值) 序列 + TCON 基址，
   再按 mt9653 的 `_mtk_tgen_init` 顺序启动输出。

### 18.2 本轮结束时的账本（最终）

| 环节 | 状态 | 依据 |
|---|---|---|
| 显存地址、GOP 窗口、pitch、格式 | ✅ | 寄存器读回 + 一次真实画面变化 |
| 引擎使能与提交 | ✅ | `CTRL0 bit10/14`、窗口 `bit11`、`BANK_SEL` 每实例一位 |
| **屏幕是否在刷新** | ❌ **不刷新** | 填白 8 MB 无反应（§14）|
| 面板/TCON 初始化 | ❌ 待启动 | **数据已入库**（`reference/tcon/TCON183.bin`），解析器需从 mboot 反推 |

## 19. ★ 09:3x —— 拿到**可读的面板配置**：`ID183_UD_VB1_8LANE_CSOT_URSA.ini`

tvconfig 里除了二进制 TCON 表，还有一份**文本面板配置**，而且正是本机面板：

```
/config/panel/ID183_UD_VB1_8LANE_CSOT_URSA.ini      967 行
  TCON_FILE = "/vendor/tvconfig/config/tcon/TCON183.bin"   ← 与 tcon_183 对应
  m_pPanelName = ST6451D02-5
```

已归档：`Documentation/mstar/m7642/reference/tcon/ID183_UD_VB1_8LANE_CSOT_URSA.ini`

### 19.1 关键参数（这就是"屏幕为什么是 3840×2160、而我们的 fb 是 1920×1080"的答案）

| 参数 | 值 | 含义 |
|---|---|---|
| `m_wPanelWidth` × `m_wPanelHeight` | **3840 × 2160** | 面板物理分辨率（UHD）|
| `m_ePanelLinkType` / `ExtType` | 10 (LINK_LVDS) / 51 | **V-by-One 8 lane，双口** |
| `m_bPanelDualPort` | 1 | 双口 |
| `m_ucPanelHSyncWidth` / `BackPorch` | 30 / 80 | 行同步 |
| `m_wPanelHStart` / `VStart` | 110 / 98 | |
| `m_wPanelHTotal` / `VTotal` | **4400 / 2260** | |
| `m_dwPanelDCLK` | **600 MHz** | |
| `osdWidth` × `osdHeight` | **1920 × 1080** | 送进 GOP 的图层尺寸 |
| `m_ucOutTimingMode` | 2 (E_PNL_CHG_VTOTAL) | |
| `m_wPanelOnTiming1/2`、`OffTiming1/2` | 30/500、220/10 | 面板上电/断电时序（ms）|

⟹ 整条链路是：**GOP 图层 1920×1080 → 缩放 → V-by-One 8 lane → 面板 3840×2160**。
所以我们把 fb 做成 1920×1080 是对的（图层尺寸），而面板端是 4K。

### 19.2 剩下的一步（现在有了全部输入）

要做的事已经**完全明确**，只剩"写代码"：

1. 用本 ini 的参数配 **TCON/tgen**（HTotal 4400、VTotal 2260、HSync 30、BackPorch 80、
   HStart 110、VStart 98、DCLK 600 MHz、V-by-One 8 lane dual port）；
2. 用 `TCON183.bin` 里的寄存器序列写面板端；
3. 打开输出（引擎已通，见 §10），GOP 图层就能持续上屏。

**注意**：600 MHz DCLK + V-by-One 8 lane 是"面板自己带 TCON"的类型（`_UD_VB1_..._URSA`），
所以 M7642 侧主要做**V-by-One 输出 + 时序**，不需要逐条推面板源极/栅极时序 —— 这比想象中简单。

## 20. 09:5x —— 只读探测：时序常量不在这些候选页里

按面板 ini 的时序值（HTotal 4400 = `0x1130`、VTotal 2260 = `0x8D4`、1125 = `0x465`、2200 = `0x898`）
扫候选 RIU 页（每页 1 KB，只读）：

| 页 | 非零字节 | 命中时序常量 |
|---|---|---|
| `0x1f220000` | 0 | – |
| `0x1f221000` | 64 | – |
| `0x1f222000` | 76 | – |
| `0x1f223000` | 30 | – |
| `0x1f261000` | 99 | – |
| `0x1f262000` | 146 | – |

⟹ TCON 侧保存的**不是原始时序值**（可能已换算成分频/计数，或写进 mboot 才知道的窗口），
所以"靠常量反查寄存器块"这条路走不通。

### 20.1 到此为止的确定结论（供后续接手）

1. **GOP 侧全通**（地址/窗口/pitch/格式/使能/提交），并且**真的出过一帧**（§10）；
2. **面板不刷新**是两个路的共性（§14，填白 8 MB 无反应）；
3. 面板端需要的**全部输入**已经拿到并入库：
   * `reference/tcon/ID183_UD_VB1_8LANE_CSOT_URSA.ini`（时序 + V-by-One 8 lane dual port + 600 MHz）
   * `reference/tcon/TCON183.bin`（面板寄存器序列，格式待解）
4. 缺的只有一样：**M7642 的 TCON/V-by-One 输出寄存器地址与使能位**
   —— 这只存在于 mboot 的（无符号）代码里。

### 20.2 建议的下一步（需要一次专注的反汇编/探针工作）

* 在 mboot 里定位"写 16 位寄存器、指针 +8"的循环（`strh` + `add ..., #8`），
  用 `TCON183.bin` 的字节特征（`0x40` 处 `"TCL"`）做交叉验证；
* 或者：**用 Android 的差异做探针** —— 在 Android 运行态 dump 一遍全 RIU 页，
  与我们的 Debian 态对比，**差异最大的页**就是显示相关块（Android 那里屏幕是亮的）。
  这条最省力，而且不需要读懂任何代码。

## 21. ★★★ 10:0x —— **写屏方法确认了**（这一节是结论）

### 21.1 显示中的那个平面（唯一）

```
gop0 / bank1 / window0   →  物理 0x1F240600
  word0  CTRL      = 0x4051   (bit0 = ENABLE)
  word4/5  DRAM_RBLK_L/H      →  0x24E00000
  word10   HEND    = 0x0780   (1920)
  word16/17 SIZE_L/H          →  0x3F4800（16bpp）或 0x7E9000（32bpp）
  word18   pitch   = 0x0780   (1920)
```

**判据（全部来自实机目视）**：

| 操作 | 屏幕反应 |
|---|---|
| 把 7 个"已使能"窗口全部清 ENABLE 并提交 | **画面消失/变黑** ⟹ 画面确实由 GOP 窗口输出 |
| 重新使能 + 把 `0x24e00000` 8 MB 全填 0xFF | 变成"上绿底错位 logo / 下黑粉竖条"的四横条 ⟹ **写入被显示** |
| 把该窗口 `size` 改成 32bpp（`0x7E9000`）并提交 | 第三横条继续变化 ⟹ 尺寸寄存器生效 |

⟹ **写屏 = 写 `0x24E00000` 这块缓冲 + 窗口寄存器（地址/尺寸/几何）+ 提交**。
这就是从没有人说清楚过的"屏显方法"，现在是实测确认的。

### 21.2 为什么还是"四条/雪花"而不是正常画面

面板是 **3840×2160**，而这一层是 **1920×1080**（`osdWidth/osdHeight`），
中间要过 **缩放器**；我们没配缩放器，所以 1080p 的图层被 4K 面板按 4 块（2×2）铺开，
每块的内容还带着 stride/格式偏差 ⟹ 就出现了"四条横带、绿底错位、雪花"。

### 21.3 剩余工作（明确）

1. 把图层 geometry 与 **scaling** 配成 1920×1080 → 3840×2160（`STRCH_HSZ/VSZ`、`HSTRCH/VSTRCH`
   这些全局寄存器，见 §2 的表）；
2. 或者干脆把图层做成 **3840×2160**（需要 16.6 MB 缓冲，当前的 `bootlogo` 保留区 16 MB 差一点，
   要用 `0x2d100000` 那块 8 MB + 另找）；
3. 一旦几何对上，fbcon 的文字就会正常显示 —— 因为**写入-显示通路已经验证**。

## 22. 10:2x —— 缩放器这组值不生效（画面仍是四条）

按 Android 运行态的值写 `STRCH_HSZ=0x3c0`、`STRCH_VSZ=0x438`、
`HSTR=0`、`VSTR=0`、`HSTRCH=0x800`、`VSTRCH=0x800`，读回确认写入成功，提交后
**画面没有任何变化**（仍是四条：绿底错位 logo / 雪花交替）。

⟹ 这一层被 4K 面板铺成 4 块的现象，**不是这组全局 stretch 寄存器控制的**，
而是 TCON/缩放器（我们还没有的那部分）决定的。

### 22.1 本轮的最终结论（可以结题的部分）

| 问题 | 答案 |
|---|---|
| 屏幕显示的是哪块内存？| **`0x24E00000`**（8 MB 起，窗口 addr 寄存器指向它）|
| 哪个窗口/寄存器组？| **gop0 · bank1 · window0 = `0x1F240600`**，`word0` CTRL（bit0 使能）、`word4/5` 地址、`word10` HEND、`word16/17` 尺寸、`word18` pitch |
| 怎么让它出图？| **写缓冲 → 配窗口（地址/尺寸/几何）→ 提交（`GOP_BAK_SEL` 每实例一位）** |
| 写入会被显示吗？| **会**（填白、改 size、开关窗口，三次都让画面发生变化）|
| 还差什么？| **几何/缩放**（4K 面板对 1080p 图层），归 TCON 管；以及**持续刷新**的稳定性 |

这就是"屏显方法"的确认结果 —— 从"完全不知道往哪写"到"写进去屏幕上真的会变"。
