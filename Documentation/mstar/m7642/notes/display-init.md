# 显示初始化：从厂方源码挖一份最小实现（2026-12-05 起步）

> 为什么需要这份东西：`HANDOFF-DISPLAY.md` §11 已经证明 **simplefb 这条路走不通** ——
> 不是显存地址不对，而是**没有人在让显示引擎持续扫描**。面板上那张"完整 logo"是
> mboot 一次性画完之后停住的静态帧（内核随后把那块 RAM 回收重用，屏幕却没有任何变化）。
> 所以要自己写一份最小的初始化：**面板/TCON 时序 + GOP 平面使能与扫描**。

## 1. 手上有什么（都是这一轮新拿到的）

| 资产 | 位置 | 说明 |
|---|---|---|
| **TCL mt9653 GPL 源码**（M7332，同 MStar 血统）| `~/coding/m7642-build/ref/mt9653/` | 只按需抓了文件；`tree.json` 是整棵树的清单（22 MB，74960 项，GitHub 分页截断过）|
| 其中 GOP 驱动 | `.../mt5870/gop/{api,drv}/` | `drvGOP.c` 111 KB、`apiGOP.c` 49 KB、`drvGOP.h` 34 KB |
| 其中面板/显示 | `.../mt5870/video_pnl/mtk_tv_drm_video_panel.c`（58 KB）、`video_display/`（下载未完成）| 有 `_mtk_tgen_init()`、`mtk_render_output_en()`、`mtk_render_cfg_crtc()` |
| **mboot 反汇编**（ARM32，装载基址 `0x27400000`）| `~/coding/m7642-attic/artifacts/mboot-2026-12-05.asm`（29 MB）| 用来取 **M7642 自己的**寄存器偏移，比 M7332 的源码可靠 |
| mboot 原件 | `~/coding/m7642-attic/artifacts/probe-out/mboot-part-full-2026-11-17.bin` | 5 MB；头里就有 `0x27400000` 装载基址 |
| GOP 块现场 dump | `artifacts/mmio/gop-1f204000-1811.txt` | `0x1f204000` 起 4 KB，419 个非零寄存器 |

## 2. mboot 里的三条硬事实（这是本轮最有用的收获）

1. **mboot 只碰这几个 RIU 页**（扫描它自己的 32 位页对齐常量）：
   `0x1f200000`、`0x1f201000`、**`0x1f204000`（25 处，最多）**、`0x1f206000`。
   ⚠ **不是** `0x1f240000` —— 我们之前一直在读的那个块（`gopread.sh` / `gop-windows.py`
   都在用）**不是 mboot 写的那个块**。这解释了为什么那里搜不到任何地址字段。
2. **64 位地址是拆成四个 16 位半字写的**，写到**连续的四个 RIU 字**上。以 `0x1f204000` 为基址的例子：
   ```
   ldr  r3, [pc, #32]     @ = 0x1f204000
   uxth r2, r1            @ 低 16 位
   lsr  r1, r1, #16       @ 高 16 位
   str  r2, [r3, #0x140]
   str  r1, [r3, #0x144]
   str  ip, [r3, #0x148]
   lsr  ip, ip, #16
   str  ip, [r3, #0x14c]
   ```
   同一函数族在 `+0x130/+0x140/+0x150/+0x160` 各有一组（每 0x10 一个槽）
   ⟹ 这就是"每个窗口一份目标地址"的写法，也解释了 §3.3 "按 32 位/16 位搜都搜不到"：
   **半字是分开存在不同偏移上的**。
3. 现场 dump `0x1f204000`（面板亮着、boot 路）里有 419 个非零寄存器，
   但 `+0x130/0x140/0x150/0x160` 四组**值完全相同**（`0xe02c 5432 a8eb 0`），
   拼成 64 位是 `0xa8eb5432e02c` —— **不是一个物理地址** ⟹ 这几个槽当时写的不是显存地址，
   说明"哪个槽是显存地址"还需要在**面板正在显示 logo 的那一刻**抓（下一轮的取证动作）。

## 3. M7332 的 GOP 驱动怎么编一个窗口（照着抄结构）

`mt5870/gop/drv/drvGOP.c` 里一个窗口的完整配置长这样（函数名即路标）：

```
_phy_to_miu_offset(u8MiuSel, phy, &tmp)              @ 物理地址 → MIU 相对偏移
KDrv_HW_GOP_SetDram_Addr(gop, win, tmp, E_GOP_RBLKAddr)   @ 目标地址
KDrv_HW_GOP_SetPitch(gop, win, pitch, vpix)               @ 行跨距
GOP_SetGopGwinHVPixel(...)                                @ 宽高与位置
KDrv_HW_GOP_SetDram_Addr(gop, win, ..., E_GOP_DRAMVstr)   @ 变体/第二地址
```

`apiGOP.h` 里的对外入口：`MApi_GOP_Init` / `MApi_GOP_InitByGOP` / `MApi_GOP_SetConfigEx` /
`MApi_GOP_IsRegUpdated`（= flip 是否生效）。

`KDrv_HW_GOP_*` 这层（真正的寄存器偏移）**不在** `mt5870/` 目录里，树清单当时被 GitHub 截断，
下一轮要补：`merak/` 或 `drivers/misc/mediatek/...` 下的 HAL 目录。

## 4. 最小实现的目标形态（写进主线的顺序）

1. **先只做"接管 mboot 已有的显示"**：mboot 在 boot 路已经把面板点亮、时序配好；
   我们只要把**正在显示的那个 GOP 窗口**的目标地址改成我们的显存（`0x2d100000` 或随便一块保留区），
   然后按它的 flip 规则"提交"。这一步如果成功，`simple-framebuffer` 立刻就有意义了。
2. 需要写下来的寄存器：窗口使能位、目标地址四半字、pitch、宽高、格式、flip/commit。
3. 这才谈得上"冷启动自己点亮面板"（面板上电序列 + tgen 时序 + PMU/gamma bin
   —— `/vendor/tvconfig/config/tcon/tcon_183/{tcon_pmu,tcon_p_gamma}.bin` 就在机器上，可直接读）。

## 5. 下一轮的具体动作（都还没做）

1. 抓**"面板正在显示 logo 时"**的 `0x1f204000` 全量（0x2000 字节够），并把 `+0x100..+0x1c0`
   的四个槽都解出来，和 mboot 反汇编里"哪个函数写哪组偏移"对上表。
2. 补 `KDrv_HW_GOP_*` 的 HAL 源码（按目录 API 逐个列 `merak/`）。
3. 用 mboot.asm 找 `0x1f204000 + 0x130` 那几组写入的**调用者**（谁给它地址），
   确认它对应 GOP 的哪一路（OSD/视频/logo）。
4. 写一个 `probes/` 里的小模块或直接写进内核：`iowrite32` 改四半字 + commit，
   看屏幕是否跟着变 —— **这是二值判据**，不依赖颜色解读。

## 6. 2026-12-05 18:4x 的事故：**早期 initcall 读这个块会把整机读死**

第一次尝试是在内核里加 `arch/arm64/kernel/m7642-gopsnap.c`，`early_initcall` 里
`ioremap(0x1f204000, 0x1000)` + 读到保留页 `0x230B1000`。烧进 boot 槽后：

> 上电 2 s 出 logo → **30 s 左右整机断电变黑**（用户现场观测）

30 s 断电不是崩溃，是 **mboot 等不到内核握手就自己收电** ✓
⟹ 那个 `early_initcall` **把总线读死了**，内核没走到握手点。

**结论**：`0x1f204000` 这个 RIU 页**不能在内核早期读**（用户态起来之后读是完全安全的，
我们已经反复读过）。**改法：把抓取放进 `/init`（用户态）第一步**：

```c
/* probes/initramfs-init.c（工作区 init.c 同步）*/
static void gop_snapshot(void)
{
	void *m = map_pa(0x1f204000UL, 0x2000);   /* /dev/mem mmap */
	...
	for (each 128 bytes) kmsg("m7642: gopsnap %03x: %08x ... x32");
}
```
调用点放在 `main()` 开头（`load_mod()` 之前），32 行、每行 32 个 32 位字，
直接进 dmesg（`/dev/kmsg`），ssh 可读 ✓

⚠ 由此还多知道一条硬件事实：**mboot 有"内核握手超时 ~30 s 就断电"的行为** ——
以后任何"早期挂住"的实验都是这个症状，别误判成电源问题。

## 7. `KDrv_HW_GOP_*` 的 HAL：**这个仓库里没有**（2026-12-05 18:2x 查证）

按目录逐个查过 `MTK_TV/{mt5870,merak}` 的全部子目录（contents API）：只有
`gop/{api,drv,msos}`、`video_pnl`、`video_display`、`ldm`、`xc`，**没有任何 `hal` 目录**；
`mt5870/gop/Makefile`、`MTK_TV/Makefile` 都 404 ⟹ 这一层不是从这里编出来的：
要么在别的仓库（TCL 的另一个 repo/prebuilt），要么是预编译的 `.o`。

**所以偏移表只能自己定**，而最权威的来源其实就是 **mboot 自己的 M7642 代码**
（`~/coding/m7642-attic/artifacts/mboot-2026-12-05.asm`，ARM32，基址 `0x27400000`）：
它已经在用 `0x1f204000 + 0x130/0x140/0x150/0x160` 那四组"四半字"写法。
M7332 的 `drvGOP.c` 只当**流程参照**（`_phy_to_miu_offset` → `SetDram_Addr` → `SetPitch`
→ `HVPixel` → `IsRegUpdated`），不当偏移依据。

## 8. 抓取仪器的三次尝试（2026-12-05 18:4x–19:3x）

| # | 做法 | 结果 |
|---|---|---|
| 1 | 内核 `early_initcall` 里 ioremap+读 | ✗ **整机读死**：上电 2 s 出 logo、30 s 断电（mboot 握手超时）|
| 2 | `/init` 里读，写到 dmesg | ✗ 没输出：dmesg 环形缓冲只留最后 ~12 s（实测 `dmesg | head` 从 11.9 s 开始），/init 那 32 行早被挤掉 |
| 3 | `/init` 里读，写进保留页 `0x230b1000`（+ 页头 `GPD1`）| ✗ 页里全是 0；而且**在 recovery 路读这个 RIU 页会把整机读死**（`/init` 走不到 switch_root，30 s 断电）|

### 8.1 三条新事实

1. **`dmesg` 只留最后 ~12 s** ⟹ 早期取证不能用 dmesg 当介质（这条对以后所有"早期日志"都适用）。
2. **同一个 RIU 页，不同启动路的安全性不同**：
   `0x1f204000` 在 **bootcmd 路**用 `/dev/mem` 读是安全的（从 shell 反复读过）；
   在 **recovery 路**读会把整机读死（mboot 那时没初始化显示块，估计时钟/电源没开）。
3. **`0x23000000` 上的 DTB 魔数不能当"我在 boot 路"的判据**：那是上一轮 bootcmd 留下的**陈旧数据**，
   recovery 路也读到 `d00dfeed`（本次实测）⟹ 判据失效，会误在 recovery 路去读那个页。

### 8.2 现在用的判据：编译期 token

`/init` 改成读 `/proc/cmdline`，只有出现 `m7642_gopsnap=1` 才抓；
token 由 DTS `bootargs` 提供，所以**只有专门为 boot 槽编译的那一份镜像**才带它：

```
build(带 token) → mk-bootslot.py → dd p8 → 上电（bootcmd 路）→ /init 抓取 → 读 0x230b1000
build(去掉 token) → 留给 ws.sh verify 用的 recovery 镜像（不会抓）
```

⚠ 最近一次（19:3x）带 token 的镜像上电后**板子没起来**（无 ping/无 ssh/无 adb），
还要用眼睛确认是"停在 logo（说明 /init 又挂在写页那一步）"还是"黑屏（只是待机）"。

### 8.3 若确认是写页挂住，下一步就换介质

`map_pa()` 是 `mmap(/dev/mem, PROT_READ|PROT_WRITE)`；对 `0x230b1000` 这种"保留但已映射"的 RAM 页
理论上没问题，但**实测可能不是**。备选：
1. 改成写 `/dev/kmsg` + 同时**提高 printk 环形缓冲**（`CONFIG_LOG_BUF_SHIFT=18`）再读 dmesg；
2. 或者让 `/init` 抓完立刻把 4 KB 写进 **eMMC 黑匣子分区**（`bb_*` 已有现成通道）；
3. 或者干脆把这 4 KB 放在**报告页**（`0x23081000`，`/init` 已经在写它）后面的空闲区。

### 8.4 结论：**不要在 `/init` 那个时刻读 `0x1f204000`**（两条路都不行）

最后一次带 token 的 boot 槽镜像：上电停在 logo、无 ssh/adb/ping ⟹ `/init` 读这个页就挂住（用户现场确认）。
而同一页在**系统起来之后**从 shell 读，反复都是好的。

| 时刻 | recovery 路 | bootcmd 路 |
|---|---|---|
| 内核 `early_initcall` | –（没试）| ✗ 读死 |
| `/init`（~0.5 s）| ✗ 读死 | ✗ 读死 |
| Debian 起来之后（≥100 s）| – | ✓ 反复读过几十次 |

⟹ **这个 RIU 块的读取需要在 mboot 交棒完成、且时钟/电源稳定之后**。
⟹ **抓取改为"系统起来后在 Debian 里读"**（`tools/host/mmio-read.sh`），
值本身是静态的（两次实测同一批值：`+0x000=0x0c`、`+0x008=0x843`…），所以"早抓"没有额外信息。
`/init` 里的探针已撤除，`bootargs` 的 `m7642_gopsnap=1` 也去掉了 ✓

## 9. 纪律：**内核类实验走 recovery 路，只有要"面板亮"才进 boot 槽**（2026-12-05 教训）

| 路 | 坏镜像的后果 | 适合做什么 |
|---|---|---|
| **recovery**（`boot-file.sh` / `ws.sh verify`）| `recoverycmd` 第一条就 `mmc erase.p misc` ⟹ **下次冷启动自动回 Android**，无损 ✓ | **所有内核/init 改动**、探测、编译验证 |
| **boot 槽**（`mmcblk0p8`）| 没有 BCB 兜底 ⟹ **坏了只能 U 盘强刷**（要人手）| 只有"必须要面板亮"的实验 |

2026-12-05 因为这条没守住，一天里救了三次砖。另外那两次的成因不同，都要记住：

1. **内核早期 / `/init` 读 `0x1f204000`** ⟹ 总线读死（`§8`）；
2. **`dd` 写 p8 没写完整**（这张卡 ~150 kB/s，16 MB ≈ 100 s，ssh 一断就半写）
   ⟹ 上电停在 logo、30 s 收电，症状和"内核挂住"一模一样 ✗

⟹ 写 boot 槽**只能用** `tools/host/flash-bootslot.sh`：它在板子上挂后台 dd、等完成标记、
再**回读 md5 对比**，不匹配就拒绝上电。

## 10. 从 mboot 反汇编里抠出来的 `0x1f204000` 寄存器图（2026-12-05 19:5x）

做法：在 29 MB 反汇编里找 25 处 `0x1f204000` 的字面量，回溯 `ldr rX, [pc, #n]` 找到基址寄存器，
再把随后 80 行里 `str/ldr rY, [rX, #off]` 的偏移全部收下来。24 个函数引用这个块。

**写过的偏移（去重）：**

```
+0x004 +0x008 +0x00c                                 (3 个)
+0x018 +0x01c +0x020 +0x024 +0x028 +0x02c +0x030 +0x034 +0x038 +0x03c
+0x050 +0x054 +0x058 +0x05c
+0x068 +0x06c +0x070 +0x074 +0x078 +0x07c
+0x140 +0x144
+0x150 +0x154
+0x160 +0x164
+0x200 +0x204 +0x208 +0x20c
```

**现场值（boot 路、T+130 s）：**

| 组 | 值 | 读法 |
|---|---|---|
| `+0x130/+0x140/+0x150/+0x160` 四组 | 全是 `e02c 5432 a8eb 0000` | 四组**完全相同** ⟹ 不是四个窗口的地址，更像常量/调色板/校验 |
| `+0x200..+0x20c` | `f011 7e00 000f 0000` | 也不是一个像地址的 64 位数 |
| `+0x060/+0x064` | `0x1bc8`=7112 / `0x1d00`=7424 | 像 **H/V total**（1080p 时序块的特征）|
| `+0x078/+0x07c` | `0x3194`=12692 / `0x10` | 同上 |

⟹ **`0x1f204000` 更像 TCON/DIP 的时序块，而不是 GOP 的窗口块。**

### 10.1 由此得到一个重要假设：GOP 基址是 `0x1f200000 + 0x40000`

mboot 的字面量里只出现 `0x1f200000`（3 处）而**没有** `0x1f240000`，
但 `0x1f200000 + 0x40000 = 0x1f240000` —— 也就是**我们一直在读的那个块**。
这条能同时解释：
* 为什么 `0x1f240000` 里有漂亮的窗口几何（`960 / 1080 / 1920 / 1920`）——那是 GOP；
* 为什么 mboot 的字面量里搜不到它——它是**算**出来的，不是常量。

⟹ 下一轮的取证动作：从 boot 路的 Debian 里 dump
`0x1f200000`、`0x1f201000`、`0x1f206000`（mboot 另外碰过的页）各 4 KB，
以及 `0x1f240000` 起 **32 KB**（之前只 dump 了 4 KB / 64 KB，且当时大多在非 boot 路），
然后按"四半字"重新扫一遍地址字段。
