# 02 — Android 内核 built-in `mstar_fb` / fb0 全流程确认

- 日期：2026-12-23
- 范围：Android 内核 Image 内 built-in `mstar_fb` 的 `mstar_fb_init` / `probe` / `remove` / `pan_display`、`_fb_gwin_update`、`_MDrv/_MHal/_HAL GOP` 调用链；fb_info/fb0 参数、fb0 内存、与 DTB/env/内核命令行/保留 RAM 的关系；built-in fb0 与 Android 用户态/HWC 及 vendor `mstar_fbdev_mi` 的边界。
- 约束：板当前不可达，未尝试 adb/串口/网络/动态测试；以下全部为静态确认或对既有在板运行态快照的复核。
- 地址约定：除非特别注明，本文函数/指令地址是 **VA**，按 `VA = 0xffffff8008080000 + file_offset`（Android Image 加载基址）换算；寄存器地址是 **物理地址**。文中 `0x88fxxxxx`、`0x90dxxxxx` 等均为完整 VA `0xffffff800xxxxxxx` 的省略写法。
- 证据等级标记：
  - **【代码确认】**：来自在板 Android Image 的指令/数据，或 vendor 模块/用户态在板二进制。
  - **【运行态确认】**：来自在板寄存器 dump/静态快照。
  - **【推断】**：由代码路径、启动顺序或输入条件推导，仍需运行态触发确认。
  - **【未确认】**：本轮指定证据集中没有可独立复核的在板快照。

---

## 0. 结论摘要（直接回答题目要求）

### 0.1 built-in `mstar_fb` 在 Android normal 的实际角色

**结论：它是一个“提前注册的 recovery/legacy fbdev”，在 normal 中仍可能以 `/dev/fb0` 存在并完成 GOP0 的全局初始化，但不是 Android normal 当前可见 UI 的扫描/窗口来源。**

分项：

1. **注册**
   - `mstar_fb_init` 是 Android Image 内的 built-in initcall（`module_init`），在用户态启动前调用 `__platform_driver_register` + `platform_device_register`，驱动/设备名都是 `Mstar-fb`。
   - `mstar_fb_probe` 在 `recovery_fbaddr != 0` 时执行 `fb_alloc_cmap` + `register_framebuffer`。env bootargs 确实带 `recovery_fbaddr=0x2D100000`，因此 **代码路径上会注册一个 fb 设备**。
   - 按注册顺序，built-in 先于 early-boot 才 `insmod` 的 vendor `mstar_fbdev_mi.ko`，所以它通常得到 **fb0**。但本轮指定证据集中没有 `/proc/fb` 或 `/sys/class/graphics/fb*/name` 的在板抓取，**实际 fbN 仍属推断/待动态确认**。
   - `fb_info->fix.id` 是 `"MStar FB"`；vendor `mstar_fbdev_mi` 的名字/ID 模板是 `"MStar FB%d"`，二者可在用户态 ioctl 结果中区分。

2. **初始化**
   - `mstar_fb_probe` 执行 GOP0 的**全局寄存器初始化**：`_HAL_GOP_Init(0)`、H/V mirror、`OutputColor(RGB=0)`、`SetGOPDst(0, GOPDst=3, FALSE)`、`EnableTransClr(FMT0, FALSE)`、`SetBlending(FALSE, coef=0xff)`。
   - 它**不调用 `_MDrv_GOP_SetGwinInfo`**，因此不写窗口格式/地址/几何/ring/CSC；也不打开窗口使能。
   - 它只会在窗口上写两个“非几何”项：`SetBlending` 清 `W_CTRL0 bit14`、写 `GWIN_ALPHA01` 低 8 位为 `0xff`；`_HAL_GOP_Init` 还会清 GOP0 window0/1 的 `DRAM_HVSTOP`。
   - 之后的条件 `IsInit(0)` / `InitGopPart(0)`：在板二进制里 `IsInit` 只读 `HS_PIPE`；而 probe 在 `SetGOPDst` 中已经经 `SetPipeDelay` 写过 `HS_PIPE`（只要 GOP0 在 `GOP_MUX` 的 mux0..2 中）。因此按 mboot 报告的 `GOP_SET_MUX=2:0:1:3` 解析（mux1→GOP0；该映射在相邻报告中为推断）以及 Android 运行态 `GOP_MUX=0x81`（同样 mux1→GOP0），**`IsInit` 为真，`InitGopPart` 被跳过**。此项依赖 probe 时刻 `GOP_MUX` 状态，见 §5.3。

3. **更新**
   - 唯一的窗口几何更新函数是 `_fb_gwin_update`，它只有一个直接调用点：`mstar_fb_pan_display` 内（`0xffffff80088f2960`）。
   - `mstar_fb_pan_display` 先执行
     `strncmp(current->comm, "recovery", strlen(current->comm))`。
     **只有 `current->comm` 是 `"recovery"` 的前缀（包括恰好 `"recovery"`）时**才进行窗口更新；否则函数直接返回 0，什么都不写。
   - `mstar_fb_blank` 也有同样的 comm 门控；不匹配时返回 `-EINVAL`（与参考源码“直接返回 0”不同）。
   - 因此 normal 下（surfaceflinger/hwcomposer/system_server 等进程名不是 `recovery` 的前缀），**built-in fb0 不更新窗口、不打开窗口**。generic fb core 仍可能调用 `fb_pan_display`（fbcon/fb_set_var/`FBIOPAN_DISPLAY`/sysfs），但驱动内门控会使其无寄存器副作用。

4. **内存**
   - fb0 使用 `mstar_fb_fix.smem_start = 0x2D100000` 起的 `1920×1080×32bpp = 0x7E9000` 字节。
   - `fix.smem_start` 来自 `recovery_fbaddr`；`fix.smem_len` 在 probe 中计算；`screen_base` 始终为 0（未 ioremap），用户态通过 mmap `smem_start + ARM_MIU0_BUS_BASE = 0x2D100000 + 0x20000000` 访问。
   - 该地址位于 env 声明的 `MI_AN_RECOVERY_BUF`（32MB）/`MI_GOP_GWIN_RB`（16MB）范围内，不是 boot logo 的 `0x24E00000`，也不是 Android normal 当前 GOP0 window0 的 `0x30244000`。
   - **normal 运行态当前 GOP0 window0 的格式/地址/混合/CSC 均与 built-in fb0 路径不符**：
     - `W_CTRL0=0x4051` → format 5（ARGB8888），blend bit14=1；
     - `W_RBLK_L/H=0x4000/0x3024` → 地址 `0x30244000`（不是 `0x2D100000`）；
     - `CSC` 控制 `0x1F240880=0x30`（bit4=1；built-in 的 format7 路径会清 bit4）；
     - `W_CTRL0 bit14=1`，而 probe 的 `SetBlending(...,FALSE,...)` 明确清 bit14；pan 路径不设置 blend。
   - 所以：**built-in fb0 是“已注册但当前不驱动可见 UI”的 recovery/legacy fbdev**；正常 UI 的 GOP0 window0 是在 probe 之后由非 built-in fb 的其它路径（MI_OSD/HWC 等厂商用户态路径或其它内核驱动；具体写者待动态确认）重写/覆盖的，不是 built-in `mstar_fb` 的窗口。

5. **一句话答案**
   - 若“可见”指 `/dev/fb0` 节点：**静态代码/启动顺序支持 built-in fb 存在（通常为 fb0）**，但实际 fbN 编号未在指定在板快照中确认。
   - 若“可见”指屏幕上 normal 画面的来源：**不是 built-in fb0**。当前 GOP0 window0 指向 `0x30244000`，不是 fb0 的 `0x2D100000`。

### 0.2 必须区分的三个 `fb`/GOP 相关概念

| 概念 | 驱动 | 缓冲/配置 | 是否 normal 可见窗口 |
|---|---|---|---|
| built-in fb0 | Image 内 `mstar_fb`，platform driver `Mstar-fb`，id `MStar FB` | `recovery_fbaddr=0x2D100000`；1920×1080×32bpp；probe 只 init GOP0 全局；`pan_display` 受 `comm=recovery` 门控 | **否**（运行时窗口不是它配置的） |
| vendor `mstar_fbdev_mi` 的 fbdev | 模块 `mstar_fbdev_mi.ko`，platform driver `Mstar-fbdev`，名字/ID 模板 `MStar FB%d` | `OsdDefine.ini [FBDEV0]`：`FB_LAYER_ID=1`、1280×720、format8、`FB_MMAP_ID=364`；内部调用 MI_OSD | 其 FBDEV0/MI layer 由 `FB_LAYER_ID=1` 经 MI_OSD 层创建路径指向 GOP1（相邻报告 06 的强推断）；运行态 GOP1 window0=`0x0060`(disabled)。不是当前可见 GOP0 window |
| normal 可见 GOP0 window0 | 由非 built-in fb 的其它路径（MI_OSD/HWC 等范围内，具体入口未在本报告闭合） | 运行态 `W_CTRL0=0x4051`（format5 ARGB8888）、`W_RBLK=0x30244000`、ring `0x7E9000`、CSC `0x30` | **是**（当前可见窗口），但不是 built-in fb0 的窗口 |

### 0.3 明确列出仍只能等动态验证的结论

1. `/proc/fb`、`/sys/class/graphics/fb*/name`、`/dev/fb*` 是否存在，built-in fb 与 vendor fb 的实际 fbN。
2. probe 时刻的实际 `GOP_MUX`，以及 `IsInit(0)` 的读出值、`InitGopPart(0)` 是否真的被跳过。
3. `mstar_fb_pan_display` 是否在 normal 被任何调用者触发，以及调用者的 `current->comm` 精确值。
4. 当前 normal 可见 GOP0 window0 的具体用户态写者（MI_OSD/HWC 或 `/dev/gflip` 等）。
5. 0x2D100000 区域在 Android 启动时是否由 Android DTB/memblock 真正从 Linux 可用 RAM 中剔除。
6. fbcon 是否真的绑定到 built-in fb0，以及 normal 是否有进程打开/映射 `/dev/fb0`。
7. Android normal 运行态的 `fb_info.var/fix`（特别是 `var.xoffset` 是否仍是 1、`fix.line_length` 是否仍为 7680）。

---

## 1. 证据清单与地址映射

### 1.1 本轮使用的在板/静态证据

| 文件 | MD5 | 用途 |
|---|---|---|
| `/home/emfox/coding/m7642-build/tmp/android-kernel.bin` | `6c650b9c2ffcfa43d1e11615d1bb286a` | Android 内核 Image（raw，19,745,280 字节，`Linux version 4.9.118+ ... MStar GCC`）；built-in `mstar_fb` 及 GOP HAL 的指令证据 |
| `/home/emfox/coding/m7642/Documentation/mstar/m7642/reference/m7642-android-kernel-symbols.txt.gz` | `6c0ca492976757c7b0dadde6f473700d` | 符号表；全部函数地址/符号名 |
| `/home/emfox/coding/m7642-build/backups/env-20261204-233433-primary.bin` | `84933171c3a275002d5ae01b65662ef8` | 在板 U-Boot env；bootargs、`recovery_fbaddr`、`MIRROR`、`GOPDst`、MI 缓冲区 |
| `/home/emfox/coding/m7642-build/backups/env-20261204-233433-backup.bin` | `84933171c3a275002d5ae01b65662ef8` | 与 primary 完全相同 |
| `/home/emfox/coding/m7642-build/analysis/android-gop-dump.txt` | `0a4b3f56424902cb11fdda4101f7c652` | Android 正常态 GOP 寄存器快照（文件内 `[gop] RIU ...`） |
| `/home/emfox/coding/m7642-build/analysis/android-sc-dump.txt` | `574d16e4fb8ca17dee347e32a2be6f1e` | Android 正常态 SC/XC/OSD 寄存器快照（文件内 `[dump] RIU ...`） |
| `/home/emfox/coding/m7642/Documentation/mstar/m7642/notes/static/display-android-sctg-2026-12-23.txt` | `103e4259f0cadbe0c4a715f2bc246cea` | 另一组在板 Android 读值：`GOP_MUX=0x81`、`GOP_BAK_SEL=0x1000`、`W_CTRL0=0x4051`、地址低/高 `0x4000/0x3024` |
| `/home/emfox/coding/m7642/Documentation/mstar/m7642/notes/static/display-android-pnl-2026-12-23.txt` | `0797e7803fb87413e9a283c8f0a891fe` | Android 正常态 PNL 读值（边界/时序辅助，本报告未逐项展开） |
| `/home/emfox/coding/m7642/Documentation/mstar/m7642/notes/static/display-android-scmux-2026-12-23.txt` | `2794d5f0ffb851e2892b7d58a4a0401a` | Android 正常态 SC mux 读值（边界辅助） |
| `/home/emfox/coding/m7642/Documentation/mstar/m7642/notes/static/display-linux-pnl-2026-12-23.txt` | `7cc85059a0f4d26413fb9570387dae07` | Linux 对照快照；仅作机制参考，不作 Android 结论 |
| `/home/emfox/coding/m7642/Documentation/mstar/m7642/notes/static/display-linux-scmux-2026-12-23.txt` | `509a156338c0c1248b2abab9fa739a48` | Linux 对照快照；仅作机制参考 |
| `/home/emfox/coding/m7642-build/tmp/tvconfig-extract/config/OSD/OsdDefine.ini` | `38ecb1c8e6a7a9b6dcf7482a7d904eb3` | vendor `[FBDEV0]`/`[MI]` 配置；证明 tvconfig 是 vendor/MI 路径，不是 built-in fb0 |
| `/home/emfox/coding/m7642-build/tmp/tvconfig-extract/config/OSD/OsdConfig.ini` | `532727177891cf396b9330a65b7236e8` | 同上（LAYER_ZORDER/LAYER_DST/VQ） |
| `/home/emfox/coding/m7642-build/tmp/tvconfig-extract/config/panel/ID108_UD_VB1_8LANE_CSOT_URSA.ini` | `8eed62ab9c8ecdddeab4b3e47da452b9` | `m_wPanelWidth=3840`、`m_wPanelHeight=2160`；`osdWidth=1920`、`osdHeight=1080`（解释 fb0 1920×1080 与 XC timing 3840×2160 的差异） |
| `/home/emfox/coding/m7642-build/backups/dtb.img` | `b3e1886db49b2299e363bf1f611e7d97` | **与 Android env/bootargs 不匹配，不能作为 Android 正常启动 DTB 的证据**（见 §6.3）；不能用来确认 0x2D100000 的保留 |
| `/home/emfox/coding/m7642/tools/tv/kernel-lab/vendor-modules/modules/mstar_fbdev_mi.ko` | `5b67f5d94d9b1321064aa878e7e33cd6` | vendor fbdev；证明它是另一条 fbdev，且也调用 `register_framebuffer` |
| `/home/emfox/coding/m7642/tools/tv/kernel-lab/vendor-modules/modules/utpa2k.ko` | `4a31f2e8f4ea962b89bc63577ab7ac1a` | MI_OSD/GOP 用户态边界参考（本报告不展开其内部） |
| `/home/emfox/coding/m7642/tools/tv/kernel-lab/vendor-modules/modules/mik.ko` | `b359a428e281612cb03f315475581935` | 同上；提供 `/dev/mik!osd` MI_OSD 层 |
| `/home/emfox/coding/m7642-build/analysis/libutopia.so` | `ba4c29b0401bf87ce5b0e46a078a3af5` | 字符串含 `/dev/gflip`、`/dev/mion` 等，无 `/dev/fb0` |
| `/home/emfox/coding/m7642-build/analysis/libmi3.so` | `b853fefdb41072b8e59d379d8fed2d6d` | 字符串含 `/dev/mik!osd`、`/dev/mik!disp` 等，无 `/dev/fb0` |
| `/home/emfox/coding/m7642-build/analysis/libimgdisp.so` | `181df4043ef4a01de3be74b37f341dac` | boundary：vendor GOP/display 用户态库，未发现 fb0 直接依赖 |
| `/home/emfox/coding/m7642-build/analysis/android-libs/mstar.hardware.hwcomposer.composer@2.3.so` | `4cba0ed8d25f938583eefb839634dda2` | HWC HIDL `Bn/Bp/Bs` 传输层；不是 HWC 实现，未见 `/dev/fb0`/MI_OSD 直接引用 |
| `/home/emfox/coding/m7642-build/analysis/android-libs/mstar.hardware.imgdisp@1.0-impl.so` | `c466ce730d6d64c5a424abbbf58cffbb` | HIDL shell；边界参考 |
| `/home/emfox/coding/m7642-build/analysis/android-libs/mstar.hardware.mmdisp@1.0-impl.so` | `7d6ba0537f4b711a4a73df9552770b6d` | HIDL shell；边界参考 |
| `/home/emfox/coding/m7642-attic/artifacts/probe-out/mboot-part-full-2026-11-17.bin` | `2db7eb81c0209e18a1b5d15a79bb2cf9` | mboot 二进制；GOP_MUX 交接由相邻报告 01 使用；本报告未重新反汇编 mboot |
| `/home/emfox/coding/m7642-attic/artifacts/mboot-2026-12-05.asm` | `9dfb50abb0ab3c3123a7eab6c7407c90` | mboot 反汇编；同上 |

> 说明：`mboot*.asm` 的地址/符号表格式与 Android Image 不同；本报告仅在“probe 时刻 GOP_MUX”这一输入条件上参考 `01-mboot-fullflow.md` 的结论，不把它当作 Android 内核 fb0 的代码证据。Android 内核 fb0 的结论全部来自本表第一行的 Image 和符号表。

### 1.2 参考源码（只能作机制参考）

| 文件 | MD5 |
|---|---|
| `m7642/tools/tv/kernel-lab/kernel_mstar-main/drivers/mstar2/drv/graphic/mdrv_graphic_io.c` | `8a61608724c6c1954b9c61cf08b65e86` |
| `m7642/tools/tv/kernel-lab/kernel_mstar-main/drivers/mstar2/hal/m7322/graphic/mhal_graphic.c` | `c468aa478bebd40829bc7d76cee7b86e` |
| `m7642/tools/tv/kernel-lab/kernel_mstar-main/drivers/mstar2/hal/m7322/graphic/mhal_graphic_reg.h` | `33c8865b1beb698b274f646d79a4ea61` |
| `m7642/tools/tv/kernel-lab/kernel_mstar-main/drivers/mstar2/hal/m7322/graphic/mhal_graphic.h` | `96d510bdf629a1c968a7fb111e113146` |
| `m7642/tools/tv/kernel-lab/kernel_mstar-main/drivers/mstar2/drv/graphic/mdrv_graphic.h` | `9aa635bb6474aa1ea926853c4ece778d` |
| `m7642/tools/tv/kernel-lab/kernel_mstar-main/drivers/mstar2/drv/graphic/mdrv_graphic.c` | `72580f2bf8a6dc6cf2bc32caaa3da4da` |
| `m7642-build/kernel/linux-full/drivers/video/fbdev/mstar-gflip.c` | `2df701e7ac21e4e7051a945bfb4cc685` |
| `m7642-build/kernel/linux-full/drivers/video/fbdev/mstar-pnl.c` | `00e6dbcdaad8f47298917fe3b5b7cec6` |

同类 `m7642-build/kernel/mstar-4.9/.../mdrv_graphic_io.c` 与 `mhal_graphic.c` 的 MD5 分别与上表前两项相同。

**重要：在板 Android Image 与上述随附 GPL 源码存在差异，不能只抄源码。** 已确认的差异见 §8.9。

### 1.3 地址换算与关键数据

- Android Image 是 raw binary，加载基址 `0xffffff8008080000`。本报告通过 `VA - 0xffffff8008080000 = file_offset` 反汇编；符号表 GV/RV 与实际指令对齐。
- `mstar_fb_init` 的指针出现在 Image 内的 initcall 表（`0xffffff800918a198`），相邻均为 `module_init` 级函数；因此它是 built-in initcall，不是模块。
- `mstar_fb_ops` 静态表在 `0xffffff8009297df8`；其后紧邻：
  - `mstar_fb_fix` 模板：`0xffffff8009297eb0`（0x50 字节）
  - `gop_dst`（bootarg `GOPDst` 保存值）：`0xffffff8009297f00`（4 字节，初值/运行值 3）
  - `mstar_fb_var` 模板：`0xffffff8009297f08`（0xa0 字节）
- 说明：`0x9297df8` 是 `struct fb_ops`，**不是** `fb_info->par`。这一点是对既有文档的重要更正，见 §8.1。

### 1.4 在板字符串与 early_param

| 字符串/对象 | VA/地址 | 说明 |
|---|---|---|
| `"Mstar-fb"` | 字符串指针在 `0xffffff8009297fd0` / `0xffffff8009298058` 指向 `0xffffff8008f4d2d0` | platform driver/device 名 |
| `"MStar FB"` | `0xffffff8009297eb0`（fix.id） | built-in fb0 的 `fb_fix_screeninfo.id` |
| `"MStar FB%d"` | vendor 模块字符串 | vendor `mstar_fbdev_mi` 的名字/ID 模板；与 built-in 区分 |
| `"recovery"` | `0xffffff8008efbfb0` | `pan_display` / `blank` 的 comm 比较字符串 |
| `"recovery_fbaddr"` | `0xffffff8009180b03` | early_param 字符串 |
| `"MIRROR"` | `0xffffff8009180afc` | early_param 字符串 |
| `"GOPDst"` | `0xffffff8009180af5` | early_param 字符串 |
| early param 表条目 | `0xffffff8009188c80`（GOPDst）、`0xffffff8009188c98`（MIRROR）、`0xffffff8009188cb0`（recovery_fbaddr） | 每项 `str, setup_func, early`；`early=1` |
| `MDrv_SYS_SetGraphicAddr` | `0xffffff80090decb8` | `kstrtoll` 成功后写 `mstar_fb_fix.smem_start` |
| `MDrv_SYS_SetGraphicMirror` | `0xffffff80090dedfc` | 写 `u8MirrorMode` |
| `MDrv_SYS_SetGraphicDst` | `0xffffff80090ded18` | 写 `gop_dst` |
| `mstar_fb_init` initcall 指针 | `0xffffff800918a198` | 表项值 `0xffffff80090deda0` |

early_param 表是 `obs_kernel_param` 形态（字符串指针 + 函数指针 + early 标志），三项的 early 都是 1；所以这些值在 `mstar_fb_init` 之前已设置。

---

## 2. 启动入口：early_param → platform driver/device → probe

### 2.1 bootargs/env 提供的输入

在板 env（primary/backup 相同）bootargs 中包含：

```text
delaylogo=true ... GOPDst=3 ... MIRROR=0 ... recovery_fbaddr=0x2D100000 ...
```

env 关键变量：

| env 变量 | 值 | 含义/本报告使用 |
|---|---|---|
| `bootargs` 内 `recovery_fbaddr` | `0x2D100000` | 经 early_param 写入 `mstar_fb_fix.smem_start`；built-in fb0 使用 |
| `bootargs` 内 `MIRROR` | `0` | `u8MirrorMode=0`，probe 关闭 H/V mirror |
| `bootargs` 内 `GOPDst` | `3` | `gop_dst=3`；`SetGOPDst` 的 destination 值；也用于 `GetXCTiming` 的 timing bank 选择 |
| `GOP_SET_MUX` | `2:0:1:3` | bootloader 侧 GOP mux 配置；不是内核 early_param。mboot 侧解析为 mux0→GOP2、mux1→GOP0、mux2→GOP1（`GOP_MUX=0x42`，见相邻 mboot 报告） |
| `bootlogo_gopidx` | `2` | bootloader logo 使用 GOP2；与 built-in fb0 的 GOP0 不同 |
| `MI_AN_RECOVERY_BUF_ADR/LEN` | `0x2D100000` / `0x2000000` | 32MB recovery 区；包含 fb0 使用的 0x7E9000 |
| `MI_GOP_GWIN_RB_ADR/LEN` | `0x2D100000` / `0x1000000` | 16MB GOP window ring 区；与 recovery 区重叠 |
| `MI_BOOTLOGO_BUF_ADR/LEN` | `0x24E00000` / `0x1000000` | bootlogo 缓冲，**不是** fb0 |
| `MI_MAP_PATH` | `config/MMAP_MI.h` | MI 显存布局文件的来源；本报告未取得该文件 |

### 2.2 `mstar_fb_init`（`0xffffff80090deda0`）

```text
mstar_fb_init
  ├─ __platform_driver_register(&Mstar_fb_driver @ 0x...9297fa8)   call @ 0x90dedc4
  └─ platform_device_register(&Mstar_fb_device @ 0x...9298058)     call @ 0x90dedd4
       └─ probe: mstar_fb_probe (0xffffff80090dea00)
```

- `Mstar_fb_driver` 在 `0xffffff8009297fa8`：`probe=0x90dea00`、`remove=0x88f2720`；`.driver.name="Mstar-fb"`（指针 `0xffffff8009297fd0`）。
- `Mstar_fb_device` 在 `0xffffff8009298058`，`.name="Mstar-fb"`。
- 该设备是**代码内注册的 platform_device**，不依赖 DTB 中某个 `Mstar-fb` 节点。DTB 是否存在同名节点不影响此路径；DTB 只可能影响该物理内存区域是否被保留。
- 失败时调用 `platform_driver_unregister`（`0x90dede4`）。

### 2.3 `mstar_fb_probe`（`0xffffff80090dea00`）逐段

| 指令位置（VA） | 动作 | 证据/说明 |
|---|---|---|
| `0x90dea54` | `framebuffer_alloc(0x388, &dev->dev)` | `x0=0x388`；调用 `0x85da39c`。按内核 API，0x388 是附加私有区大小；源码把它写成了 `sizeof(fb_info)` 的形态 |
| `0x90dea70` | 读 `fb_info+0x370`（par） | `ldr x0,[x19,#880]` |
| `0x90dea74` | 写 `fb_info+0x328` = `0xffffff8009297df8` | **这是 `fbops`，不是 `par`** |
| `0x90dea78` | 写 `fb_info+0x358` = 刚读的 par 值 | `pseudo_palette = par` |
| `0x90dea7c` | 读 `[0xffffff8009297ec0]`（`mstar_fb_fix.smem_start`），为 0 则失败 | 失败则 `printk("[Graphic Driver]parsing recovery buffer address error in bootargs\n")`，返回 `-ENOTTY`（`0x90dec1c`） |
| `0x90dea90` | `printk` 输出 `mstar_fb_fix.smem_start` | 仅在非零分支 |
| `0x90dea94` | `_MDrv_GRAPHIC_GetXCTiming(&w,&h, gop_dst)` | 第三个参数取自 `0x9297f00`；`GOPDst=3` |
| `0x90deaa8` | `if (w > 0x77f)` | 1920×1080 硬编码分支 |
| `0x90deab0..0x90deac8` | 写全局 `mstar_fb_var` 的 xres/yres/xres_virtual/yres_virtual = 1920/1080 | `x21+0x110` 对应 var 模板 |
| `0x90deacc` | 否则 `MDrv_GRAPHIC_GetPixelModeSupport()`；false 时把宽度向下清 bit0..2 | 在板二进制 `0x88f4424` 返回 1；本机走 1920×1080 分支 |
| `0x90deb14` | `memcpy(fb_info+0x70, 0x...9297f08, 0xa0)` | 复制 `mstar_fb_var` 模板到 `fb_info->var`（var 偏移 +0x70） |
| `0x90deb24` | `memcpy(fb_info+0x110, 0x...9297eb0, 0x50)` | 复制 `mstar_fb_fix` 模板到 `fb_info->fix`（fix 偏移 +0x110） |
| `0x90deb44` | `fix.smem_start = mstar_fb_fix.smem_start` | 读 `0x9297ec0` 的 64 位值，写 `fb_info+0x120` |
| `0x90deb4c` | `fix.smem_len = xres*yres*(bpp>>3)` | 目标 `fb_info+0x128`；本机 `1920*1080*4=0x7E9000` |
| `0x90deb50` | `_MDrv_GRAPHIC_Init(GOP0)` | 无条件；进入 `_HAL_GOP_Init(0)` |
| `0x90deb58` | 读 `u8MirrorMode`（`0xffffff800946e5e0`）并跳表 | 0→OFF，1→HV，2→V-only，3→H-only |
| `0x90debcc` | `_MDrv_GRAPHIC_OutputColor_EX(GOP0, DRV_GOPOUT_RGB=0)` | 清 CTRL0 bit10 |
| `0x90debdc` | `_MDrv_GRAPHIC_SetGOPDst(GOP0, gop_dst=3, FALSE)` | 进入 `_HAL_GOP_GWIN_SetDstPlane`；见 §5.2 |
| `0x90debec` | `_MDrv_GRAPHIC_EnableTransClr_EX(GOP0, FMT0, FALSE)` | 清 CTRL0 bit11 |
| `0x90dec00` | `_MDrv_GRAPHIC_SetBlending(GOP0, win0, FALSE, 0xff)` | 清 `W_CTRL0 bit14`，写 `GWIN_ALPHA01=0x...ff` |
| `0x90dec08` | `MDrv_GRAPHIC_IsInit(GOP0)` | 读 `HS_PIPE`；见 §5.3 |
| `0x90dec14` | 若 `IsInit==FALSE` → `MDrv_GRAPHIC_InitGopPart(GOP0)` | 唯一 direct call；见 §5.3 |
| `0x90dec40` | `fb_alloc_cmap(&fb_info->cmap @+0x280, 256, 0)` | 失败则 `framebuffer_release` |
| `0x90dec50` | `register_framebuffer(fb_info)` | 失败则 `fb_dealloc_cmap` + `framebuffer_release` |
| `0x90dec5c` | `platform_set_drvdata(dev, fb_info)` | `platform_device+184`（0xb8）写入 fb_info |
| `0x90dec6c` | `printk(" fb%d: Mstar frame buffer device")` | 参数为 `fb_info->node`（+4） |

**对既有文档的更正提醒：** `0x9297df8` 被错误写成 `S_GRAPHIC_PAR`（见 §8.1）。实际它是 `mstar_fb_ops`；`fb_info->par`（+0x370）在 `0x90dea84` 被清 0，`pseudo_palette`（+0x358）保存额外私有区指针。

### 2.4 probe 的失败/清理路径

- `smem_start==0`：`0x90dec1c` 直接返回 `-ENOTTY`，**不释放已分配的 fb_info**（与参考源码一致，是一个错误路径泄漏；在 env 带 `recovery_fbaddr` 的正常启动中不会走）。
- `fb_alloc_cmap` 失败：`framebuffer_release`。
- `register_framebuffer` 失败：`fb_dealloc_cmap`、`framebuffer_release`。
- 成功路径没有其他失败分支。

### 2.5 `mstar_fb_remove`（`0xffffff80088f2720`）

```text
remove(dev):
  if (dev == NULL) → printk + return -ENOTTY
  _MDrv_GRAPHIC_GWIN_Enable(GOP0, win0, FALSE)   call @ 0x88f2748
  _MDrv_GRAPHIC_UpdateReg(GOP0)                  call @ 0x88f2750
  pinfo = platform_get_drvdata(dev)             ldr [dev,#184] @ 0x88f2754
  bGwinEnable = 0                                strb wzr @ 0x88f275c
  if (pinfo) unregister_framebuffer(pinfo)      call @ 0x88f2768
             framebuffer_release(pinfo)          call @ 0x88f2770
```

- built-in 驱动不能被卸载，正常启动不会走 remove；但 `mstar_fb_destroy` 可作为 fb core 释放路径。
- `mstar_fb_destroy`（`0xffffff80088f25c0`）读取 `fb_info->screen_base`（`+0x348`，本轮追踪为 0）→ 非零才 `iounmap`；随后 `framebuffer_release`。因为 probe 从未设置 `screen_base`，正常 destroy 不会 iounmap。

### 2.6 `_mstar_fb_mmap`（`0xffffff80088f25f8`）

- 入口参数为 `(fb_info, vma)`。
- 读 `fb_info->fix.smem_start`（`+0x120`）；为 0 则返回 `-ENOTTY`。
- 计算 `vma->vm_pgoff = (fix.smem_start + 0x20000000) >> PAGE_SHIFT`；`0x20000000` 是 Android Image 中 `MIU0_BUS_OFFSET` 的实际常量。
  - 本机：`0x2D100000 + 0x20000000 = 0x4D100000`；PFN `0x4D100`。
- `vm_get_page_prot` → `remap_pfn_range(vma, vm_start, pgoff, size, prot)`；失败返回 `-EAGAIN`。
- 驱动**没有**用 `ioremap` 建 kernel VA，`screen_base` 保持 0。
- 驱动没有对 `vma` 大小与 `fix.smem_len` 做显式比较；映射范围由 VMA 决定。

---

## 3. `fb_info`、format、bpp、分辨率与注册

### 3.1 `fb_info` 字段偏移（从在板二进制反推）

| 字段 | `fb_info` 偏移 | 证据 |
|---|---:|---|
| `node` | `+0x4` | probe 末尾 `printk(fb%d)` 从 `[x19,#4]` 取值 |
| `flags` | `+0x8` | probe 写 0（`FBINFO_FLAG_DEFAULT`）；vendor 模块写 1 |
| `var` | `+0x70` | `memcpy` 目标 `x19+0x70`；`mstar_fb_set_par` 读 `+0x70+24` 的 bpp |
| `fix` | `+0x110` | `memcpy` 目标 `x19+0x110`；`smem_start` 在 `+0x120`，`smem_len` 在 `+0x128` |
| `cmap` | `+0x280` | `fb_alloc_cmap(&fb->cmap, 256, 0)` |
| `fbops` | `+0x328` | probe 写 `0x9297df8`；`fb_ops` 表指针 |
| `screen_base` | `+0x348` | `mstar_fb_destroy` 读取并可能传给 `iounmap` |
| `pseudo_palette` | `+0x358` | probe 写 `par` 值；`mstar_fb_setcolreg` 使用 |
| `par` | `+0x370` | probe 读后置 0 |

这些偏移是**在板结构布局**，不要用本报告以外的通用 Linux 头文件假设去覆盖它；例如本报告的 var/fix 偏移与参考源码的字段顺序一致，但很多既有笔记把偏移写错了一个 0xa0。

### 3.2 `mstar_fb_var` 模板（`0xffffff8009297f08`，0xa0 字节）与 probe 后值

静态模板（从 Image 数据段直接读出）：

| 字段 | 静态值 | probe 后（当前 timing=GC 3840×2160 时） |
|---|---:|---:|
| `xres` | 0 | 1920 |
| `yres` | 0 | 1080 |
| `xres_virtual` | 0 | 1920 |
| `yres_virtual` | 0 | 1080 |
| `xoffset` | 1 | **仍为 1**（probe 未改） |
| `yoffset` | 0 | 0 |
| `bits_per_pixel` | 32 | 32 |
| `grayscale` | 0 | 0 |
| `red` | offset 16,length 8 | 同 |
| `green` | offset 8,length 8 | 同 |
| `blue` | offset 0,length 8 | 同 |
| `transp` | offset 24,length 8 | 同 |
| `activate` | 0 | 0 |
| `height/width` | -1 / -1 | -1 / -1 |
| `pixclock` | 8037 | 8037 |
| `left/right_margin` | 64 / 64 | 64 / 64 |
| `upper/lower_margin` | 32 / 32 | 32 / 32 |
| `hsync_len` | 64 | 64 |
| `vsync_len` | 2 | 2 |
| `vmode` | 0（NONINTERLACED） | 0 |

关键点：

- probe 只改 `xres/yres/xres_virtual/yres_virtual`；`xoffset=1` 未清零。若有人以这个 var 调用 `pan_display`，`_fb_gwin_update` 的地址会多 `4` 字节（`+xoffset*4`）。
- `var` 的像素位域描述是 red[23:16]/green[15:8]/blue[7:0]/alpha[31:24]（ARGB8888 布局），但 `_fb_gwin_update` 固定写 `clrType=7`（`E_DRV_GOP_COLOR_ABGR8888`）。这是一个代码级不一致；见 §5.4。
- `mstar_fb_set_par`（`0xffffff80088f20ac`）只更新 `fix.visual`、`fix.xpanstep`、`fix.line_length` 三个字段，**不写任何寄存器**；`switch(var.bits_per_pixel)`：32/16 → `FB_VISUAL_TRUECOLOR` 且保留 bpp，1 → `FB_VISUAL_MONO01` 且按 8bpp 计算，其他值 → `FB_VISUAL_PSEUDOCOLOR` 且按 8bpp 计算。其 line_length 公式按二进制反汇编与源码一致（16/32bpp 走 `xres_virtual*bpp/8`）。

### 3.3 `mstar_fb_fix` 模板（`0xffffff8009297eb0`，0x50 字节）与 probe 后值

| 字段 | 静态模板 | probe 后 |
|---|---:|---:|
| `id` | `"MStar FB"` | `"MStar FB"` |
| `smem_start` | 0 | `0x2D100000`（early_param） |
| `smem_len` | 0 | `0x7E9000`（1920×1080×4） |
| `type` | 0 (`FB_TYPE_PACKED_PIXELS`) | 0 |
| `type_aux` | 0 | 0 |
| `visual` | 2 (`FB_VISUAL_TRUECOLOR`) | 2 |
| `xpanstep` | 8 | 8 |
| `ypanstep` | 1 | 1 |
| `ywrapstep` | 1 | 1 |
| `line_length` | `0x1E00` (7680) | 7680（probe 不调用 set_par 时保持） |
| `mmio_start` | `0x08000000` | 同一模板（**不是**实际 GOP MMIO 地址；本驱动不靠此字段访问寄存器） |
| `mmio_len` | `0x10000000` | 同一模板 |
| `accel` | 0 (`FB_ACCEL_NONE`) | 0 |

`fix` 由 probe 在 `0x90deb24` 从 `0x9297eb0` 复制 0x50 字节；`smem_len` 由 `0x90deb4c` 覆盖。`fix.visual`/`line_length` 只有在 fb core 调 `set_par` 才会按 bpp 重算；probe 不调用 `set_par`，因此正常 initial 值是模板值。

### 3.4 `fb_ops` 表和驱动提供的操作

`mstar_fb_ops` 在 `0xffffff8009297df8`，关键条目：

| ops 偏移 | 函数 | VA | 行为 |
|---|---|---|---|
| `+0x28` | `mstar_fb_check_var` | `0xffffff80088f2258` | 调整/校验 bpp、xres_virtual/yres_virtual，限制 `line_length*yres_virtual <= 0x7E9000` |
| `+0x30` | `mstar_fb_set_par` | `0xffffff80088f20ac` | 仅改 `fix.visual/xpanstep/line_length`，无硬件写 |
| `+0x38` | `mstar_fb_setcolreg` | `0xffffff80088f2140` | 写 pseudo_palette（regno<16） |
| `+0x48` | `mstar_fb_blank` | `0xffffff80088f26d0` | comm 前缀 `"recovery"` 才返回 0；否则 `-EINVAL`；无硬件 blank |
| `+0x50` | `mstar_fb_pan_display` | `0xffffff80088f2868` | comm 门控后的窗口更新；详见 §4 |
| `+0x58` | `mstar_fb_fillrect` | `0xffffff80088f2210` | 空函数（只有 mcount/return） |
| `+0x60` | `mstar_fb_copyarea` | `0xffffff80088f2228` | 空函数 |
| `+0x68` | `mstar_fb_imageblit` | `0xffffff80088f2240` | 空函数 |
| `+0x90` | `_mstar_fb_mmap` | `0xffffff80088f25f8` | mmap 物理 `smem_start + 0x20000000` |
| `+0xa0` | `mstar_fb_destroy` | `0xffffff80088f25c0` | `screen_base` 非零才 iounmap，然后 release |

没有 `fb_open`/`fb_release`/`fb_read`/`fb_write`/`fb_ioctl` 实现；`fb_fillrect/copyarea/imageblit` 是 no-op。即 built-in fb0 是一条**以 mmap 为主、不在内核里画图**的 fbdev。

---

## 4. `pan_display` / `_fb_gwin_update`：唯一的窗口初始化路径

### 4.1 comm 门控（恢复模式专用）

`mstar_fb_pan_display`（`0xffffff80088f2868`）：

| 指令位置 | 动作 |
|---|---|
| `0x88f28a8` | `strlen(current->comm)`（`current` 在 `sp_el0+0x788`） |
| `0x88f28bc` | `strncmp(current->comm, "recovery", strlen(current->comm))` |
| `0x88f28c0` | `if (result != 0) return 0` |
| `0x88f28ec` 之后 | 进入 4.x 段 |

**精确语义**：不是“strcmp 完全等于 recovery”，而是用 `len(comm)` 作为比较长度。只要 `comm` 是 `"recovery"` 的前缀（如 `"reco"`、`"recover"`、`"recovery"`）就匹配；`"recoveryx"` 或 `"SurfaceFlinger"` 不匹配。`current->comm` 为空的情况在真实任务中不会发生（即使发生，`strncmp(...,0)==0` 也会匹配）。

同样的模式在 `mstar_fb_blank`（`0xffffff80088f26d0`）中：`strlen` @ `0x88f26f0`、`strncmp` @ `0x88f2704`、不匹配返回 `-EINVAL`（`0x88f2714`）。

### 4.2 generic fb 调用者与“只在 recovery 调用”的准确边界

`fb_pan_display`（`0xffffff80085d6e48`）在构建的 Image 中至少有这些调用点：

| 调用点 | 所在函数 | 说明 |
|---|---|---|
| `0xffffff80085d4be8` | `bit_update_start` | fbcon 滚动/位图路径 |
| `0xffffff80085d744c` | `fb_set_var` | 模式/pan 设置 |
| `0xffffff80085d7b90` | `do_fb_ioctl` | `FBIOPAN_DISPLAY` |
| `0xffffff80085dab8c` | `store_pan` | sysfs `pan` 写入 |

所以 **“pan_display 只在 recovery 调用”严格说不成立**：normal 的 generic fb 层也可能调用到 `fb_pan_display`。但 `mstar_fb_pan_display` 内部会用 `current->comm` 门控；非 recovery 前缀的调用会成功返回但**不写任何寄存器**。这条门控还覆盖 `mstar_fb_blank`。normal 的 `surfaceflinger/hwcomposer/system_server` 通常不匹配；由于本报告没有 normal 的进程/调用栈快照，**不能把“normal 没有调用”当作最终确认，只能确认“调用了也不写”**。

### 4.3 进入门控后的调用序列

`mstar_fb_pan_display(var, info)`（`var=x0`, `info=x1`）：

| 指令位置 | 动作 |
|---|---|
| `0x88f290c` | `_MDrv_GRAPHIC_GetXCTiming(&w@x29+0x34, &h@x29+0x36, gop_dst=3)` |
| `0x88f2924` | `_MDrv_GRAPHIC_SetStretchWin(GOP0, 0, 0, var.xres, var.yres)` |
| `0x88f2938` | `_MDrv_GRAPHIC_SetHScale(GOP0, TRUE, var.xres, timing_w)` |
| `0x88f294c` | `_MDrv_GRAPHIC_SetVScale(GOP0, TRUE, var.yres, timing_h)` |
| `0x88f2960` | `_fb_gwin_update(&var, &info)` |
| `0x88f2964` | 读 `bGwinEnable`（`0xffffff800946e5f0`） |
| `0x88f298c` | 若未使能：`_MDrv_GRAPHIC_GWIN_Enable(GOP0,0,TRUE)` |
| `0x88f2994` | 随后 `_MDrv_GRAPHIC_UpdateReg(GOP0)` |
| `0x88f299c` | `bGwinEnable = 1` |
| `0x88f296c` | `memcpy(&mstar_fb_var, var, 0xa0)`（把当前 var 写回全局模板） |

调用顺序与参考源码 §`_fb_strewin_update` / pan 的恢复分支一致。`GetXCTiming` 也使用同一个 `gop_dst` 作为第三参数；`gop_dst == 9` 会走 XC bank `0x1F266e0c...`，否则走 `0x1F262010...`。本机 `GOPDst=3`，走后者。
- `0x1F262010 = 0xA8`、`0x1F262014 = 0xFA7` ⇒ timing width = 0xFA7-0xA8+1 = 3840；
- `0x1F262018 = 0x27`、`0x1F26201c = 0x896` ⇒ timing height = 0x896-0x27+1 = 2160。
- probe 比较 `w > 0x77F` 后固定 fb 为 1920×1080；因此 fb0 的 **fb 分辨率是 1920×1080，而 XC/panel timing 是 3840×2160**，由 `SetHScale/VScale` 在恢复路径做 2× 放大。panel 配置也给出 3840×2160 panel、1920×1080 OSD。

### 4.4 `_fb_gwin_update`（`0xffffff80088f27a8`）精确语义

- 签名按参考源码是 `(struct fb_var_screeninfo *fbvar, struct fb_info *pinfo)`；在板反汇编中 **`x1`（pinfo）完全未被使用**。基址用的是全局 `mstar_fb_fix.smem_start`（`0xffffff8009297ec0`），不是 `info->fix.smem_start`。
- bytes/pixel：`bpp == 1 ? 1 : bpp >> 3`。
- 基址/偏移：
  - 读 `smem_start`；若 `<= 0x7FFFFFFF` 取低 32 位，否则取 0（等价于 `_phy_to_miu_offset` 在 `PhysAddr < ARM_MIU1_BASE_ADDR (0x80000000)` 时取 MIU0、`Offset=PhysAddr`；超出时 MIUSel/offset 保持初始 0）。
  - `addr = base + (xoffset + xres_virtual*yoffset) * bytes_per_pixel`。
- `_MDrv_GRAPHIC_MIUSel(GOP0,0)`：调用点 `0x88f2808`，写 `MIU_SEL`（低 2 位 0）。
- 组装 `DRV_GWIN_INFO`：
  - `HStart=0`、`HEnd=var.xres`、`VStart=0`、`VEnd=var.yres`、`Pitch=var.xres_virtual`、`Addr=addr`、`clrType=7`（`E_DRV_GOP_COLOR_ABGR8888`）。格式常量在指令 `0x88f281c`：`mov w3,#7`。
- `_MDrv_GOP_SetGwinInfo(GOP0, 0, &gi)`（`0x88f2850`），之后 `_MDrv_GRAPHIC_UpdateReg(GOP0)`（`0x88f2858`）。
- `_fb_gwin_update` **不调用** `GWIN_Enable`；窗口使能由 pan 返回路径的 `bGwinEnable` 分支完成。
- `_fb_gwin_update` 的 `WinInfo.u16Pitch` 传的是 `xres_virtual`（pixels），而 `_HAL_GOP_SetGwinInfo` 将它按 `32/bpp` 对齐后写 `DRAM_RBLK_HSIZE`；见 §5.4。

### 4.5 `pan_display` 的回归/清零行为

- 第一次成功门控的 pan：`_fb_gwin_update`（写地址/几何/格式/ring/CSC），然后 `GWIN_Enable(TRUE)`（清 `CTRL0 bit11`、置 `W_CTRL0 bit0`），再 `UpdateReg`，最后 `bGwinEnable=1`。
- 之后的 pan：仍更新 `_fb_gwin_update`（含 `UpdateReg`），但不再调用 `GWIN_Enable`/额外的 `UpdateReg`。
- `bGwinEnable` 是全局 `0xffffff800946e5f0`；`mstar_fb_remove` 会清 0。
- `pan_display` 成功后把传入的 `var` 复制回全局 `mstar_fb_var`（`0x9297f08`）。注意这**不**同步 `fb_info->var`（`fb_info->var` 由 fb core 管理）；在 normal 中由于门控不通过，连这份全局模板也不更新。

---

## 5. GOP0 / MDrv / MHal 写入者、时机与寄存器

### 5.1 `_HAL_GOP_Init(0)`：probe 的无条件全局初始化

调用路径：`mstar_fb_probe` @ `0x90deb50` → `_MDrv_GRAPHIC_Init(0)` @ `0x88f29a8` → `_HAL_GOP_Init(0)` @ `0x88f3024`。

| 物理寄存器/字段 | 动作（函数内指令位置） | 时机 |
|---|---|---|
| `0x1F240400 CTRL0 bit0` | 清 0（`0x88f3080`） | 每次 probe 的 `_MDrv_GRAPHIC_Init` |
| `CTRL0 bits1,2` | 清 0（`0x88f30a4`，mask `0xfff9`） | 同上 |
| `0x1F240404 CTRL1` | 高字节写 `0x41`（`0x88f30cc`，mask `0xff00`） | 同上 |
| `CTRL0 bit14` | 置 1（`0x88f30f4`） | 同上 |
| `0x1F240408 RATE` | 写 `0x18`（`0x88f3114`） | 同上 |
| `CTRL0 bit10` | 清 0（`0x88f3138`） | 同上（RGB output） |
| `0x1F240464 BW` | bits8..12=`0x1f00`（`0x88f3164`），低 8 位=`0xd0`（`0x88f3188`） | 同上 |
| `0x1F2404EC OLDADDR` | 清 bits0..1（`0x88f31a8`，mask `0xfffc`） | 同上 |
| `0x1F240650/654`（win0 HVSTOP L/H）、`0x1F2406d0/6d4`（win1 HVSTOP L/H） | 写 0（`0x88f31bc/31cc/31dc/31ec`） | 仅 `GOP0`（循环 window0..1） |

注意：`_HAL_GOP_Init` 不写 `GOP_MUX`、`GOP_BAK_SEL`、`BANK_FWR`、`MULTI_ALPHA`、`OSD enable`、`W_CTRL0 format/address`。

### 5.2 `_MDrv_GRAPHIC_SetGOPDst(0,3,FALSE)`：probe 中实际还写了哪些东西

调用链：`0x90debdc` → `_MDrv_GRAPHIC_SetGOPDst`（`0x88f2aa4`）→ **直接** `_HAL_GOP_GWIN_SetDstPlane`（`0x88f4854`）。

在板 `_HAL_GOP_GWIN_SetDstPlane(gop=0, dst=3, bOnlyCheck=0)` 按 `dst=3` 走：

| 被调用/寄存器 | 证据 | 行为 |
|---|---|---|
| `MHal_GOP_SetOcEnable(0,3)` | `0x88f49c8`；函数 `0x88f47b8` | 扫描 `GOP_MUX` 的 mux0..2；对匹配 GOP0 的 field，在 `0x1F2405dc` 清除对应 bit（dst≠9 时清；mux1→bit13） |
| `MHal_GOP_SetPipeDelay(0,3)` | `0x88f49d4`；函数 `0x88f3214` | 读 `0x1F262010`（XC_BK10_04_L）作基准；对匹配 GOP0 的 mux0..2，写 `0x1F24043c HS_PIPE` 为 `基准 + {0x7c,0x82,0x88}`（mux0/1/2）；dst==9 时写 0 |
| `_HAL_GOP_SetGOPClk(0,3)` | `0x88f49e0`；函数 `0x88f35d0` | dst=3、gop0 时清 `0x1F201700`（GOP0CLK）bits[5:2] |
| `0x1F240474` | `0x88f49f4` → `0x88f4940` | 读改写：对 dst=3 清 bit11 |
| `0x1F240404 CTRL1` | `0x88f4964..` | bits[8:0]=2，保留 bits[15:9] |
| `0x1F240400 CTRL0` | `0x88f4998..` | 置 bit14 |

**这一点非常关键**：既有文档曾把 `MHal_GOP_SetPipeDelay` 的调用点 `0x88f490c/0x88f49d4` 说成“模板化/无符号 helper，不在 InitGopPart”。它们确实不在 InitGopPart，但**位于 `_HAL_GOP_GWIN_SetDstPlane` 内，而 probe 的 `SetGOPDst` 会调用它**。因此 probe 在 `IsInit` 之前就已经写了 `HS_PIPE`。详见 §8.4。

### 5.3 `MHal_GRAPHIC_IsInit` 与 `MHal_GRAPHIC_InitGopPart` 的真实条件行为

`mstar_fb_probe` 的顺序（`0x90dec08` → `0x90dec14`）是：先 `IsInit(0)`，若为 FALSE 才 `InitGopPart(0)`。

**在板 `MHal_GRAPHIC_IsInit(0)`（`0x88f4440`）只读一个寄存器**：

```text
GetBnkOfstByGop(0) -> 0
read 0x1F24043c (HS_PIPE)
return (HS_PIPE != 0)
```

- 读指令在 `0x88f4494`，比较/返回在 `0x88f44a8..0x88f44ac`。
- 它**不**检查 `BANK_FWR`、也不检查 `XC_BK00_06_L`（这与随附 GPL 源码的 3 条件版本不同，见 §8.4）。

**在板 `MHal_GRAPHIC_InitGopPart(0)`（`0x88f4614`）**（只有 IsInit==FALSE 才会执行）：

| 物理寄存器/字段 | 写入值 | 指令位置 |
|---|---:|---|
| `0x1F240400 CTRL0 bit15` | 置 1 | `0x88f467c` |
| `0x1F2404f0 MULTI_ALPHA bit10`（GOP `GOP_OP_VDE_SEL`，“VOP timing select”） | 置 1 | `0x88f46a4` |
| `0x1F240540 BANK_FWR bit7`（`GOP_PIXEL_BASE_EN`） | 置 1 | `0x88f46cc` |
| GOP0CLK（`0x1F201700`）bit0 | 清 0 | `0x88f4780..0x88f4794` |
| GOP1：清 GOP0CLK bit8；GOP2：清 GOP2CLK（`0x1F201704`）bit0 | — | `0x88f46e0..0x88f46f0` / `0x88f4798` |
| 对 mux=0..2 中 `GOP_MUX` field == GOP0 的 mux，调用 `MHal_GOP_SetOSDBEnable(mux)` | 置 `0x1F260018` 的 bit(15-mux) | 循环 `0x88f46f8..0x88f4728`；调用点 `0x88f4778` |

- **它不调用 `MHal_GOP_SetPipeDelay`**；`0x88f4614` 函数体内没有该 `bl`。这与 GPL 源码的 InitGopPart 不同。
- `MHal_GOP_SetOSDBEnable` 的 bit 映射（在板）：mux0→bit15、mux1→bit14、mux2→bit13、mux3→bit12、mux4→bit11；InitGopPart 的循环只到 mux2，所以最多影响 bit15..13。
- 因为 probe 的 `SetGOPDst` 已经调用 `SetPipeDelay`，只要 `GOP_MUX` 的 mux0..2 中有 GOP0，`HS_PIPE` 就已被写成非零（即使基准 XC 值为 0，mux1 的值也是 0x82），随后 `IsInit` 必然返回 TRUE，**`InitGopPart` 不会执行**。正常启动时 mboot 交接的 `GOP_MUX` 按相邻报告 `01-mboot-fullflow.md` 的推断为 `0x42`（mux0→GOP2、mux1→GOP0、mux2→GOP1），Android 运行态为 `0x81`（mux0→GOP1、mux1→GOP0、mux2→GOP2）；两者都把 GOP0 放在 mux1。因此本条在 normal 下是**强推断成立**（依赖 probe 时刻 `GOP_MUX` 仍含 GOP0；实际可用 ftrace 验证）。
- 若上条成立，则 **built-in mstar_fb 在 normal 不会写** `CTRL0 bit15`、`MULTI_ALPHA bit10`、`BANK_FWR bit7`、`OSD enable` 位；这些运行态值的其他来源只能是 bootloader/MI_OSD/HWC 等。运行态 `CTRL0=0x4018`（bit15=0）与此一致。

**注意区分“GOP 内 VOP 选择”和“SC 级 VOP/Mode1”**：

- InitGopPart 可能写的 `MULTI_ALPHA bit10` 是 GOP 实例自己的 VOP timing select；它不是 `0x1F26216C`。
- `0x1F26216C` 的 VOP path/Mode1 位在 Android Image 中没有对应的 `MDrv_GOP_VOP_Path_Sel`/`HAL_GOP_SetGOPEnable2Mode1` 符号；`mstar_fb` 的调用链不包含它们。运行态 `0x1F26216C=0xC2` **不是 built-in mstar_fb 写的**（来源需由 bootloader/MI_OSD 链确认）。

### 5.4 `MHal_GOP_SetGwinInfo`（`0x88f3984`）：仅在 `pan_display` 门控通过时执行

输入 `DRV_GWIN_INFO`：`HStart,HEnd,VStart,VEnd,Pitch,Addr,clrType`。

- `bpp = table[fmt]`，表在 VA `0xffffff8008d90640`（文件 offset `0xd10640`）：`{2,2,2,2,1,4,2,4,2,2,2,2}`，即 format 5、7 都是 4Bpp。
- 对齐（本板二进制）：`unit = 32/bpp`（fmt 4Bpp → 8 像素）；地址按 32 字节对齐；`Pitch/HStart/HEnd` 按 `unit` 对齐。
- 写入（`GOP0, win0`；指令地址为 VA）：

| 物理寄存器 | 写入值（格式化为 fmt=7 的本机值） | 指令位置 |
|---|---|---|
| `0x1F240600 W_CTRL0` | `(old & ~0xF0) \| (fmt<<4)`；fmt7 → 保留低 4 位并置 0x70（**不改 bit0 使能、bit14 blending**） | `0x88f3ae0` |
| `0x1F240604` / `0x1F240608`（W_RBLK_L/H） | 地址按 32B 对齐后的低/高 16 位；fb0 的 `0x2D100000` → `0x0000 / 0x2D10` | `0x88f3b1c` / `0x88f3b40` |
| `0x1F240610` HSTR | `bpp * aligned(HStart)`；本机 0 | `0x88f3b80` |
| `0x1F240614` HEND | `aligned(HEnd)`；本机 1920 | `0x88f3ba0` |
| `0x1F240618` VSTR | `VStart`；本机 0 | `0x88f3bc0` |
| `0x1F240620` VEND | `VEnd`；本机 1080 | `0x88f3be0` |
| `0x1F240624` RBLK_HSIZE | `aligned(Pitch)`；本机 1920 | `0x88f3b58` |
| `0x1F240640/644` RBLK_SIZE_L/H | `bpp * (VEnd-VStart) * aligned(Pitch)`；本机 `4*1080*1920=0x7E9000` → lo `0x9000` / hi `0x7E` | `0x88f3c00` / `0x88f3c0c` |
| `0x1F240630/634` DRAM_VSTR_L/H | V mirror 时 `HEnd*(VEnd-1)*bpp`，否则 0 | `0x88f3c98..0x88f3ca4`（分支）/ `0x88f3d04..0x88f3d10`（清零） |
| `0x1F240880` CSC 控制 bit4 | **fmt7 → 清 bit4**；fmt9 → 置 bit4；fmt8 → 仅打印不支持，不改；其他格式 → 清 bit4 | 跳表 `0xffffff8008d90614`；分支 `0x88f3c28`（置）/`0x88f3cac`（清）/`0x88f3d18`（fmt8 打印） |

> **对既有文档的更正**：`display-vendor-seq.md` 将 CSC 跳表概括为“fmt≠8 → 清 bit4；fmt=8 → 打印不支持”。在板二进制中 **format 9 是置 bit4**（不是清），format 8 是打印后不写 CSC；其余格式才清 bit4。该区分对 YUV422 很关键。

- 除上述 bit4 外，`MHal_GOP_SetGwinInfo` **不写 CSC 系数矩阵**（`0x1F240800..`）。运行态 CSC 矩阵和 CSC 控制 `0x30` 只能由其他路径提供。
- `_fb_gwin_update` 硬编码 `clrType=7`，所以其 CSC 分支一定走“清 bit4”路径；运行态 `0x1F240880=0x30`（bit4=1）明确不是这条路径写入的结果。

### 5.5 写入者/时机/运行态总表（built-in fb 相关）

下表按“函数/寄存器”列出。运行态值来自 §1.1 的 dump；标注 `?` 的是未抓取或无法归属。

| 物理地址 | 寄存器/字段 | built-in 写者（函数 @ VA） | 写入时机 | 运行态值 | 备注 |
|---|---|---|---|---|---|
| `0x1F240400` | CTRL0 bit0/1/2/10/11/12/13/14/15 | `_HAL_GOP_Init`（`0x88f3024`）、`_HAL_GOP_SetHMirror/VMirror`（`0x88f3344/33e0`）、`_HAL_GOP_OutputColor_EX`（`0x88f347c`）、`_HAL_GOP_EnableTransClr_EX`（`0x88f382c`）、`_HAL_GOP_GWIN_SetDstPlane`（`0x88f4854`）、`_HAL_GOP_GWIN_Enable`（`0x88f40f0`）、`MHal_GRAPHIC_InitGopPart`（`0x88f4614`，条件） | probe；pan enable；remove | `0x4018` | bit14=1、bit10=0、bit12/13=0、bit15=0；bit3/4 的最终来源不归因于 fb 路径 |
| `0x1F240404` | CTRL1 高字节/低 9 位 | `_HAL_GOP_Init`（高字节 `0x41`）；`SetDstPlane`（低 9 位=2） | probe | `0x0002` | `_HAL_GOP_Init` 的 `0x4100` 高位后来被清；`SetDstPlane` 的 low9=2 保留 |
| `0x1F240408` | RATE | `_HAL_GOP_Init` | probe | `0x18` | 与该初始化一致 |
| `0x1F24043c` | HS_PIPE | `SetDstPlane`→`MHal_GOP_SetPipeDelay`（`0x88f3214`） | probe 的 `SetGOPDst`，在 `IsInit` 之前 | `0x11c` | 当前 token 可能已被用户态改写；probe 写值取决于 XC 基准与 mux |
| `0x1F240464` | BW | `_HAL_GOP_Init` | probe | `0xdfd0` | 与 init 写 `0x1fd0` 不同，后续被改 |
| `0x1F240474` | bit11 | `SetDstPlane`（dst=3 清） | probe | `0x8020`（bit11=0） | 与 probe 一致 |
| `0x1F24047c` | MIU_SEL bits1:0 | **只有** `_fb_gwin_update`→`_MDrv_GRAPHIC_MIUSel`（`0x88f2a70`） | 仅 recovery-prefix pan | `0x1000`（低 2 位 0） | probe 不调用；运行态值来自其它路径 |
| `0x1F2404ec` | OLDADDR bits0:1 | `_HAL_GOP_Init` | probe | `0x8123` | 运行态 bit0=1，说明后续被改写 |
| `0x1F2404f0` | MULTI_ALPHA bit10 | `MHal_GRAPHIC_InitGopPart`（条件） | 仅当 IsInit==FALSE | `0x1790`（bit10=1） | normal 大概率跳过 InitGopPart；该值应来自其它路径 |
| `0x1F240540` | BANK_FWR bit7 | `MHal_GRAPHIC_InitGopPart`（条件） | 仅当 IsInit==FALSE | 未抓取 | 同上 |
| `0x1F2405dc` | OC bits12..14 | `SetDstPlane`→`MHal_GOP_SetOcEnable`（`0x88f47b8`） | probe | 未抓取 | 对匹配 GOP0 的 mux 操作 |
| `0x1F2405f8` | GOP_MUX（只读） | **无 built-in fb 写者**；只读 | — | `0x81` | 由 mboot/用户态写；boot 交接为 0x42（见 mboot 报告） |
| `0x1F2405fc` | GOP_BAK_SEL bit12 | `_HAL_GOP_UpdateReg`（`0x88f41b4`），由 `_fb_gwin_update`/pan enable/remove 调用 | recovery-prefix pan 或 remove | `0x1000` | probe **不调用** UpdateReg；normal 中该值来自其它路径 |
| `0x1F240600` | W_CTRL0 bit14（blend）、bits7:4（format）、bit0（enable） | `_HAL_GOP_SetBlending`（`0x88f4350`，probe 清 bit14）、`MHal_GOP_SetGwinInfo`（pan 写 format）、`_HAL_GOP_GWIN_Enable`（pan/remove 写 bit0） | probe / pan | `0x4051` | normal 的 format5、bit14=1、bit0=1 均不能由 built-in 路径产生（probe 清 bit14；pan 被门控且 fmt7） |
| `0x1F240604/608` | W_RBLK_L/H（地址） | `MHal_GOP_SetGwinInfo` | 仅 pan | `0x4000/0x3024` → `0x30244000` | 与 fb0 `0x2D100000` 不同 |
| `0x1F240614/620/624` | HEND/VEND/PITCH | `MHal_GOP_SetGwinInfo` | 仅 pan | `0x780`/`0x438`/`0x780` | HSTR (`0x1F240610`) / VSTR (`0x1F240618`) 未在快照中抓取；运行时几何值不能据此外推出是 fb 路径（地址/格式不符） |
| `0x1F240628` | GWIN_ALPHA01 | `_HAL_GOP_SetBlending`（低 8 位 0xff） | probe | `0x80ff` | 低 8 位 0xff 与 probe 一致；高字节来自其它 |
| `0x1F240640/644` | RBLK_SIZE_L/H | `MHal_GOP_SetGwinInfo` | 仅 pan | `0x9000/0x7e` → `0x7E9000` | 与 fb0 的 smem_len 数值巧合一致；帧缓冲源仍不是 fb0（地址不同） |
| `0x1F240880` | CSC 控制 bit4 | `MHal_GOP_SetGwinInfo`（fmt 跳表） | 仅 pan | `0x30` | fmt7 路径会清 bit4（→0x20）；运行值 bit4=1 来自其它路径 |
| `0x1F260018` | OSD enable bits15..11 | `MHal_GOP_SetOSDBEnable`（`0x88f44c4`），由 `InitGopPart` 条件调用 | 仅 IsInit==FALSE | `0xF800`（5 位全 1） | InitGopPart 最多影响 mux0..2 且只对 GOP0 所在 mux；全部 5 位必然有其他写者 |
| `0x1F201700` / `0x1F201704` | GOP0CLK / GOP2CLK | `SetDstPlane`→`_HAL_GOP_SetGOPClk`（`0x88f35d0`）；`InitGopPart`（条件） | probe / 条件 | 未抓取 | dst=3、gop0 时清 GOP0CLK bits[5:2] |
| `0x1F262010..1c` | XC timing | **只读**（`_MDrv_GRAPHIC_GetXCTiming`） | probe/pan | `0xA8/0xFA7/0x27/0x896` | 用于计算 3840×2160；非写者 |
| `0x1F26216c` | SC VOP path / Mode1 位 | **无 built-in fb 写者**（Image 无 `MDrv_GOP_VOP_Path_Sel`/`SetGOPEnable2Mode1` 符号） | — | `0xC2` | 不是 built-in mstar_fb 写的 |

> 表中“运行态值”来自 `android-gop-dump.txt`（GOP 区）、`android-sc-dump.txt`（0x1F260018/0x1F262xxx）以及 `display-android-sctg-2026-12-23.txt`（0x1F2405fc/0x600 块）。行号示例：`android-gop-dump.txt:2` 为 `0x1F240400=0x4018`，`:42` 为 `GOP_MUX=0x81`，`:43` 为 `W_CTRL0=0x4051`，`:44-45` 为地址低/高；`android-sc-dump.txt:4` 为 `0x1F260018=0xF800`，`:449-452` 为 XC timing，`:495` 为 `0x1F26216c=0xC2`。

### 5.6 运行态与 probe 的一致性/不一致（归因结论）

- **一致的**：`CTRL0=0x4018` 的 bit14/10/12/13/15，`RATE=0x18`，`CTRL1` 低 9 位=2，`0x1F240474` bit11=0，`GWIN_ALPHA01` 低 8 位=0xff，`GOP_MUX` 0x81 的 GOP0 在 mux1。这些与 probe 的初始化/`SetGOPDst` 写值相符或至少不矛盾。
- **不一致/后来被覆盖的**：`CTRL1` 高位 `0x4100` 被清零、`BW=0xDFD0`、`OLDADDR=0x8123`（bit0=1）、`W_CTRL0=0x4051`、地址 `0x30244000`、CSC `0x30`、`OSD=0xF800`、`VOP=0xC2` 等。
- **归因限制**：运行态 dump 是在系统运行后读取的，无法区分 bootloader、probe、MI_OSD/HWC 或其它内核驱动各自的贡献。上表只能给出“built-in fb 路径一定会写/可能写/绝不写”的静态结论；不能把运行态值直接归因于 built-in fb。
- **可确定性归因的强证据**：
  - `W_CTRL0 bit14=1` 与 probe 的 `SetBlending(FALSE)` 清 bit14 相反，且 pan 路径不设置 blend，因此至少有一次非 built-in fb 的写入把 blend 打开。
  - `W_RBLK=0x30244000` 不在 fb0 的 `0x2D100000..0x2DBE9000` 范围内，因此 normal 当前窗口不是 fb0 的 buffer。
  - `CSC 0x1F240880=0x30` 的 bit4=1 与 fmt7 路径清 bit4 相反。
  - `0x1F26216C` 的 VOP/Mode1 位不在 Image 的 `mstar_fb` 调用链里。
  - 以上几条使“normal 可见 GOP0 window0 = built-in fb0 的窗口”这一说法不成立。

---

## 6. 内存清单

### 6.1 fb0 的缓冲与映射

| 项目 | 值 | 证据 |
|---|---|---|
| 物理地址 | `0x2D100000` | env bootargs `recovery_fbaddr`；early_param → `mstar_fb_fix.smem_start`（`0xffffff8009297ec0`） |
| 大小 | `0x7E9000` = 8,294,400 字节 = 1920×1080×4 | probe `0x90deb4c` `fix.smem_len = xres*yres*(bpp>>3)`；与 `android-gop-dump` 的 ring 值 `0x7E9000` 数值相同但属于不同窗口 |
| 分辨率/格式 | 1920×1080，32bpp，BGRX/GOP format7（若 pan 路径） | `mstar_fb_var` 模板 + probe 的 1920×1080 硬编码；`_fb_gwin_update` 的 clrType=7 |
| line_length | `0x1E00` = 7680（1920×4，32B 对齐） | `mstar_fb_fix` 模板 / `set_par` 公式 |
| 地址对齐 | 起始地址 1MiB 对齐；`_HAL_GOP_SetGwinInfo` 对地址按 32B 对齐 | 0x2D100000；函数 `0x88f3984` 内部对齐逻辑 |
| kernel VA | 无（`screen_base=0`） | probe 未设置；destroy 读取 +0x348 为 0 |
| 用户态 mmap | `smem_start + 0x20000000 = 0x4D100000` → PFN `0x4D100` | `_mstar_fb_mmap` @ `0x88f2638`/`0x88f2678`；二进制常量 `0x20000000` |
| `mstar_fb_var.xoffset` | 模板为 1，probe 未清 0 | 会影响 pan 路径地址（`+4`）；normal 是否被 fb core 改动未确认 |
| `fix.smem_len` / window 缓冲长度 | `0x7E9000` / 同一数值；无 double buffer | probe 公式 & runtime ring |

**与保留 RAM 的关系**：fb0 直接使用 bootargs 给定的物理地址，不在 kernel 中做 `ioremap`/`memblock_reserve`；它假定该区间在 Linux 可用 RAM 之外或已被保留。env 把该区间声明为 `MI_AN_RECOVERY_BUF`（32MB）和 `MI_GOP_GWIN_RB`（16MB）。**Android 启动时具体的 memory node/reserved-memory 是否剔除了该区间，必须由 Android DTB 或在板 `/proc/device-tree` 确认；本报告无法从提供的 `dtb.img` 证明。**

### 6.2 MMIO 区域与 GOP bank 布局

在板 HAL 的访问关系：

- `mstar_pm_base` + `0x200000` 是 RIU 窗口；根据运行态物理地址反推，RIU 窗口物理基址为 `0x1F200000`（`mstar_pm_base` 等价物理基址为 `0x1F000000`）。
- 每个 GOP 实例的 bank stride = `0x600` 字节；一个实例内有 3 个 0x200 字节子 bank：global / window / CSC。
  - GOP0：global `0x1F240400`，window0 `0x1F240600`，window1 `0x1F240680`，CSC `0x1F240800`。
  - GOP1：global `0x1F240a00`，window0 `0x1F240c00`，CSC `0x1F240e00`。
  - GOP2：global `0x1F241000`，window0 `0x1F241200`，CSC `0x1F241400`。
  - 运行态 `0x1F240680=0x0060`（GOP0 window1 禁用）、`0x1F241000=0xC018`（GOP2 CTRL0）、`0x1F241200=0x0060`（GOP2 window0 禁用）与上述布局一致。
- 寄存器访问 stride 是 4 字节（`GOP_REG(bk,reg)` 的 reg 索引与 HAL 的 16-bit 访问组合）；上表物理地址均按运行态 dump 锚定。
- 其他相关区域：
  - `0x1F201700` GOP0CLK / `0x1F201704` GOP2CLK（clock 区）。
  - `0x1F260018` OSD enable（XC_BK00_06_L）。
  - `0x1F262010..0x1F26201c` XC timing（XC_BK10_04..07）。
  - `0x1F26216c` SC VOP/Mode1（built-in fb 不写）。
  - `0x1F2405f8` GOP_MUX / `0x1F2405fc` GOP_BAK_SEL / `0x1F24043c` HS_PIPE / `0x1F2404f0` MULTI_ALPHA / `0x1F240540` BANK_FWR / `0x1F2405dc` OC enable。

- **built-in mstar_fb 使用的 MMIO 逻辑区域**：GOP0 global/window0/CSC、GOP_MUX/GOP_BAK_SEL/HS_PIPE 等全局寄存器、XC timing 读、OSD enable 条件写、GOP0CLK 写。它不写 GOP1/GOP2 的窗口。
- 运行态 `[gop] RIU 0xefb80000`、`[dump] RIU 0xedd80000` 是采集工具自己的 VA 映射，不代表内核 `mstar_pm_base` 的当次 VA；本文只用它们携带的物理寄存器值。

### 6.3 0x2D100000 相关的 env / DTB 地址

| 来源 | 地址/值 | 说明 |
|---|---|---|
| bootargs `recovery_fbaddr` | `0x2D100000` | fb0 的 `smem_start` |
| `MI_AN_RECOVERY_BUF_ADR` / `LEN` | `0x2D100000` / `0x2000000` | 32MB |
| `MI_GOP_GWIN_RB_ADR` / `LEN` | `0x2D100000` / `0x1000000` | 16MB；与上面的起始地址相同 |
| `MI_BOOTLOGO_BUF_ADR` / `LEN` | `0x24E00000` / `0x1000000` | bootlogo，非 fb0 |
| `bootlogo_gopidx` | `2` | bootloader logo 在 GOP2；与 built-in fb0 的 GOP0 不同 |
| 运行态 GOP0 window0 `RBLK` | `0x30244000` | 不是 fb0 缓冲区 |
| 运行态 GOP0 window0 `RBLK_SIZE` | `0x7E9000` | 与 fb0 `smem_len` 数值相同，但地址不同；不能说明是 fb0 |
| 提供的 `dtb.img` | bootargs `root=/dev/ram0 rw init=/sbin/init ...`，`memory@20200000` 仅 128MB | **与 Android env/bootargs 不匹配**；不能作为 Android 正常启动 DTB 的证据，不能用于确认上述保留区 |

**结论**：0x2D100000 从 env 层面看是 bootloader 的 MI recovery/GOP ring 区；fb0 只是使用它。Android 内核 fb 驱动本身不负责保留。取得 Android 的 DTB/`/proc/device-tree` 并检查 reserved-memory 之前，**不能确认** Linux 不会把这块物理 RAM 分配给别人。

---

## 7. 与 Android 用户态 / HWC / vendor `mstar_fbdev_mi` 的边界

### 7.1 vendor `mstar_fbdev_mi.ko` 也注册 framebuffer，不是 built-in fb0

在板 vendor 模块的 .init.text 中：

- `.init.text` 内 `framebuffer_alloc` 调用点（section offset 0x2f4）和 `register_framebuffer` 调用点（section offset 0x614）；模块的 `init_module`（0x840）调用 `__platform_driver_register` + `platform_device_register`。
- platform driver 名是 `"Mstar-fbdev"`（区分 built-in 的 `"Mstar-fb"`）。
- 它的名字/ID 模板字符串是 `"MStar FB%d"`（带 `%d`）；built-in 的 `fix.id` 是固定的 `"MStar FB"`。
- 它读取 `OsdDefine.ini`/`OsdConfig.ini` 的 `[FBDEV0]`（`FB_LAYER_ID=1`、`FB_WINDOW_WIDTH/HEIGHT=1280/720`、`FB_WINDOW_FORMAT=8`、`FB_MMAP_ID=364`、`FB_DFB_RESERVED=1`），并调用 MI_OSD。
- 它在 Android 用户态 early-boot 通过 `insmod` 加载，晚于 built-in 的 initcall；因此 built-in 先取得更小的 fb minor（通常 fb0），vendor 通常为 fb1+。但**实际 fbN 未抓取**。
- 这意味着：仅凭 dmesg 里的 `"Mstar frame buffer device"` 或 `MStar FB` 不能判定是哪一条路径；built-in 的打印不含 `[FBDEV]` 前缀，vendor 的打印格式是 `"[FBDEV] %s fb%d: Mstar frame buffer device"`，但两者文本部分近似。

### 7.2 built-in fb0 不读 tvconfig 的 OSD/FBDEV 配置

Android Image 中含 `MStar FB`、`Mstar-fb`、`recovery_fbaddr` 等字符串，但**没有** `OsdDefine`/`OsdConfig`/`FB_LAYER_ID`/`FB_MMAP_ID`/`BOOTLOGO_GOPINDEX` 等字符串。因此：

- built-in fb0 的分辨率来自 XC timing + 硬编码 1920×1080，bpp 来自静态模板 32，不来自 `OsdDefine.ini`/`OsdConfig.ini`。
- `[FBDEV0]`/MI 配置属于 vendor `mstar_fbdev_mi`/MI_OSD 路径，不能用来解释 built-in fb0 的 `fix/var`。

### 7.3 HWC / 用户态库与 fb0

在提供的 Android 用户态库中：

- `mstar.hardware.hwcomposer.composer@2.3.so` 是 HIDL 的 `IComposer`/`Bn/Bp/Bs` 生成代码/传输层，不是 HWC 实现；其字符串中没有 `/dev/fb0`，也没有对 `libmi3`/`libutopia` 的直接 NEEDED。
- `libmi3.so` 的 `/dev/` 字符串中有 `/dev/mik!osd`、`/dev/mik!disp` 等，没有 `/dev/fb0`。
- `libutopia.so` 的 `/dev/` 字符串中有 `/dev/gflip`、`/dev/mion` 等，没有 `/dev/fb0`。
- `mstar.hardware.imgdisp/mmdisp` 实现是 HIDL shell/transport；未见 `/dev/fb0` 引用。
- 因此，已有的用户态显示路径更明确地指向 **MI_OSD/utopia/GOP ioctl**，而不是 built-in `/dev/fb0`。但 HWC 的真实可执行文件和 `hwcomposer13.ini` 未取得，**不能排除某个 Android 进程（如 bootanim）打开 fb0**；需要运行时 fd/进程/ioctl 证据确认。
- HWC 侧的具体用户态路径和写入点已在相邻报告 `06-fbdev-hwc-userspace.md` 展开；本报告只确认：built-in fb0 不是当前可见 GOP0 window0 的写入者。

### 7.4 normal 中 fb0 的“可见性”结论

| 语义 | 结论 | 证据等级 |
|---|---|---|
| `/dev/fb0` 节点由 built-in 注册 | 代码路径/顺序上成立；env 参数满足；实际 minor 未抓取 | 静态确认 + 运行态待确认 |
| 屏幕上 normal 画面来自 built-in fb0 | **否**；当前 GOP0 window0 指向 0x30244000、format5、blend开启，非 fb0 的 0x2D100000/format7 | 静态+运行态确认（“不是它”） |
| built-in fb0 有正常渲染用途 | 无：fillrect/copyarea/imageblit 为空，`screen_base=0`，pan/blank 被门控，probe 不配置窗口 | 代码确认 |
| recovery/legacy 用途 | 是：`recovery_fbaddr`、`pan_display`/`blank` 的 comm 门控、`bGwinEnable` 首次 pan 使能；符合 recovery fb 角色 | 代码确认 |
| norm 是否有人 open/mmap fb0 | 未确认（无运行态 fd 证据） | 未确认 |

> 旁证说明：既有笔记 `notes/confirmed-facts.md`、`notes/hardware.md` 曾记录 `/sys/class/graphics/fb0/name=MStar FB`、`/dev/graphics/fb0` 的 id=`MStar FB`、`smem_start=0x2d100000`、`smem_len=8294400`、`line_length=7680`、`bpp=32`。若该记录来自 Android normal 启动，则它支持 built-in fb0 的注册与 `MStar FB` 标识；但本轮指定证据集中没有 `/proc/fb`/`/sys/class/graphics` 的原始抓取，且原始采集来自 Android 还是 Linux simplefb 实验未在本次复核中确认，因此本文不把它计入“已确认”。相邻报告 `06-fbdev-hwc-userspace.md` 也明确指出未取得运行态 `/sys/class/graphics`。

---

## 8. 对既有结论的复核（重点）

> 以下只列出本次在板二进制/运行态快照能够直接判定、且与既有文本有出入或容易误导的项。既有文档中的正确部分不重复。

### 8.1 `display-vendor-seq.md` §4.1 把 `mstar_fb_ops` 误判成 `mstar_fb_par`

- **既有说法**：`0x90dea74` 是 `fb->par = &S_GRAPHIC_PAR`（`0x9297000+0xdf8`）；后续 `par[+200]` 是 `smem_start`；`fb->var` 在 `fb+0x110`。
- **在板二进制**：
  - `0x90dea74` 是 `str x21,[x19,#808]`，即 `fb_info+0x328` = `fb_info->fbops`；`x21=0xffffff8009297df8`，这是静态 `mstar_fb_ops` 表首地址。
  - `0x90dea70` 读 `fb_info+0x370`（`par`）；`0x90dea78` 把它写入 `fb_info+0x358`（`pseudo_palette`）；`0x90dea84` 把 `fb_info+0x370` 清 0。因此 `fb_info->par` 最终为 NULL，不是 `&S_GRAPHIC_PAR`。
  - `fb_info+0x70` 是 `var`；`fb_info+0x110` 是 `fix`。`0x90deb14` 的目标是 `x19+0x70`（var），`0x90deb24` 的目标是 `x19+0x110`（fix）。
  - `0x90deb44` 读取的是 `mstar_fb_fix.smem_start`（`0x9297ec0`，64 位），不是 `par+0xC8` 的 u32。
- **影响**：若按旧文把 `0x9297df8` 当作 per-device `par`，会误判 `fix/var` 的归属和 `fb_info` 字段偏移；应改为 `fbops` 表 + 独立的静态 `mstar_fb_fix`/`mstar_fb_var` 模板。

### 8.2 `par[+264]` 不是“gwin 索引”，而是 bootarg `GOPDst`

- **既有说法**：`MDrv_GRAPHIC_GetXCTiming(..., par[+264])` 的 `par[+264]` 是“gwin 索引”。
- **在板证据**：
  - early_param 表 `0xffffff8009188c80` 的字符串是 `"GOPDst"`，setup 函数是 `MDrv_SYS_SetGraphicDst`（`0xffffff80090ded18`），它把解析值写入全局 `0xffffff8009297f00`（与 `mstar_fb_ops` 表相邻，但不在表内）。
  - env bootargs 中 `GOPDst=3`。
  - probe 在 `0x90dea94` 以 `[0x9297df8+0x108]` 即 `0x9297f00` 作为 `GetXCTiming` 的第三个参数；在 `0x90debdc` 又以同一值传给 `SetGOPDst`。
  - 该值在 `SetGOPDst` 里是 `EN_DRV_GOP_DST_TYPE`（3 = `E_DRV_GOP_DST_OP0`）；在 `GetXCTiming` 里只判断是否等于 9（9 走另一组 XC timing bank）。
- **正确表述**：`par[+264]` 是 bootarg `GOPDst` 控制的 `gop_dst`，不是 window 索引。

### 8.3 `pan_display`/`blank` 的门控是前缀比较，且 generic fb 层也会调用

- **既有说法**：“`pan_display` 只在 recovery 调用” / “只有 `comm=="recovery"` 才更新”。
- **在板证据**：
  - `mstar_fb_pan_display`：`strlen(current->comm)` → `strncmp(current->comm, "recovery", len)`；`len` 是 `strlen(comm)`，不是固定 8。因此是**前缀匹配**，不是精确相等。
  - `mstar_fb_blank` 同样：在板二进制中有 comm 门控，不匹配返回 `-EINVAL`；GPL 源码的 blank 是直接返回 0。
  - generic `fb_pan_display`（`0xffffff80085d6e48`）有调用点位于 `bit_update_start`（`0xffffff80085d4be8`）、`fb_set_var`（`0xffffff80085d744c`）、`do_fb_ioctl`（`0xffffff80085d7b90`）、`store_pan`（`0xffffff80085dab8c`）。
- **正确表述**：“normal 的 generic fb 层可以调用到 `fb_pan_display`，但 `mstar_fb_pan_display` 的 comm 前缀门控使非 recovery 前缀调用没有寄存器副作用。”不能把“驱动没有被调用”作为结论。

### 8.4 `HS_PIPE`/`IsInit`：probe 自身在 `SetGOPDst` 中已经写 `HS_PIPE`

- **既有说法**（§109.2 等）：`IsInit` 读 `HS_PIPE`；如果 bootloader 留下的值非零就跳过 InitGopPart；`MHal_GOP_SetPipeDelay` 只有位于“模板化/无符号 helper”的两个调用点，不在 InitGopPart。
- **在板二进制**：
  - `MHal_GRAPHIC_IsInit` **只**读 `0x1F24043c HS_PIPE`（不是 BANK_FWR + HS_PIPE + XC 三条件；GPL 源码版本是三条件）。
  - `_HAL_GOP_GWIN_SetDstPlane` 内 `0x88f49d4` 调用 `MHal_GOP_SetPipeDelay`；而 `SetDstPlane` 由 probe 的 `SetGOPDst` 调用（`0x90debdc` → `0x88f2aa4` → `0x88f4854`）。`SetPipeDelay` 对每个 `GOP_MUX` mux0..2 中匹配 GOP0 的 mux 写 `HS_PIPE`；`dst != 9` 时写 `XC_BK10_04_L + 0x7c/0x82/0x88`，`dst == 9` 时写 0。
  - 因为 `GOPDst=3`，且 boot 的 `GOP_SET_MUX=2:0:1:3`（mboot 侧报告推断为 mux1→GOP0，见 `01-mboot-fullflow.md`）、Android 运行态的 `GOP_MUX=0x81`（mux1→GOP0）都把 GOP0 放在 mux1，**probe 自己会使 `HS_PIPE` 非零**；随后 `IsInit` 返回 TRUE，`InitGopPart` 被跳过。
- **正确表述**：probe 的 `IsInit` 早于 `InitGopPart`，但它读取的 `HS_PIPE` 已被同一 probe 的 `SetGOPDst` 路径写过；所以“非零来自 bootloader”不是必要条件。`InitGopPart` 的 `CTRL0 bit15` / `MULTI_ALPHA bit10` / `BANK_FWR bit7` / `OSD enable` 在 normal 下大概率没有执行。

### 8.5 `MHal_GOP_SetGwinInfo` 的 CSC 跳表：format9 置 bit4，format8 不写

- **既有说法**：CSC 跳表 `0x8d90614=21..21,3c,00,...`；fmt≠8 → 清 bit4，fmt=8 → 打印不支持。
- **实际表（VA `0xffffff8008d90614`，表项为 signed byte × 4 相对 `0x88f3c28`）**：
  - fmt 0..7、10、11：`0x21` → `0x88f3cac`（`old & ~0x10`，清 bit4）；
  - fmt 8：`0x3c` → `0x88f3d18`（打印“not support color fmt”，**不写 CSC**）；
  - fmt 9：`0x00` → `0x88f3c28`（`old | 0x10`，**置 bit4**）。
- 目标寄存器是 GOP0 CSC 控制 `0x1F240880`（不是 `0x1F240800` 矩阵起点）；GOP1/GOP2 分别 +0x600/+0xc00。
- **正确表述**：`fmt9`（YUV422）必须置 bit4；`fmt8` 只是打印不支持且保持原 CSC；其余格式清 bit4。`_fb_gwin_update` 使用 fmt7，故恢复路径会清 CSC bit4；normal 的 CSC `0x30`（bit4=1）不是该路径结果。

### 8.6 “Android final GOP0 必须按 fb0 路径（32bpp/0x30240000）初始化”是错误归因

- **既有说法**（DISPLAY-SCAN §109.4 等）：Android 最终 GOP0 需要被初始化成 fb0 路径（32bpp/0x30240000 等）。
- **复核**：
  - fb0 的 `smem_start` 是 `0x2D100000`（env `recovery_fbaddr`），`smem_len=0x7E9000`；`0x30244000` 是 **当前运行态 GOP0 window0 的 `W_RBLK`**（`0x1F240604=0x4000`, `0x1F240608=0x3024`），不在 fb0 缓冲区内。
  - fb0 的窗口路径（pan）使用 `clrType=7`（ABGR8888），当前运行态 `W_CTRL0=0x4051` 的格式域是 5（ARGB8888）。
  - probe 不写窗口格式/地址；当前窗口的 `W_CTRL0 bit14=1` 与 probe 的 `SetBlending(FALSE)` 相反；probe 的全局初始化也不改 `0x30244000`。
- **正确表述**：`0x30244000` 是**正常可见的非 built-in 路径（MI_OSD/HWC 等厂商用户态路径，具体写者待确认）**的窗口缓冲，不是 built-in fb0 的缓冲；不能因为 GOP0 window0 可见就把它归为 fb0 路径。

### 8.7 “系统可见 fb0 (built-in) → GOP0 ARGB8888 enabled”的关联不成立

- **既有说法**（DISPLAY-SCAN §129/§130 一带）：把运行态可见 GOP0 window0 的 `ARGB8888/enabled` 直接关联为“built-in mstar_fb 的可见层”。
- **复核**：built-in mstar_fb 的 probe 只做全局 init、blend/alpha 和条件 InitGopPart；**不写窗口格式/地址/使能**（`W_CTRL0 bit0` 只在 pan enable 中置位，且 pan 受 recovery 前缀门控）。运行态 `W_CTRL0=0x4051`（format5、enable、blend on）不是 built-in fb0 产生的。
- **更准确的表述**：built-in fb0 与正常可见窗口**共用 GOP0 实例号**，但不是同一个配置路径；不能从“GOP0 win0 存在”反推 built-in fb0 的窗口被启用。GOP0 的可见窗口由非 built-in fb 的厂商用户态路径（MI_OSD/HWC 等，具体写者待确认）配置。

### 8.8 其它较小的更正/补充

- **`bpp==1` 的 `smem_len`**：既有 `display-vendor-seq.md` 说 bpp=1 按 1 字节。在板 probe 的 `fix.smem_len` 代码是 `xres*yres*(bits_per_pixel>>3)`，没有 bpp=1 特判；bpp=1 时结果是 0（本机 bpp=32，不影响实际值）。参考源码也如此。
- **`probe` 的“窗口完全没碰”**：更准确地说，probe 不调用 `SetGwinInfo`，但会通过 `SetBlending` 写 `W_CTRL0 bit14`/`GWIN_ALPHA01`，通过 `_HAL_GOP_Init` 清 window0/1 的 `HVSTOP`；这些是非几何窗口写。
- **`MHal_GOP_SetPipeDelay` 调用点的归属**：应在既有文档中补上“位于 `_HAL_GOP_GWIN_SetDstPlane` 内，且由 probe 的 `SetGOPDst` 到达”，不要写成“模板化 helper，与 probe 无关”。

### 8.9 参考源码与在板二进制的已知差异（避免照抄）

| 功能 | 随附 GPL 源码 | 在板 Android Image（本报告权威） |
|---|---|---|
| `MHal_GRAPHIC_IsInit` | 检查 `BANK_FWR`、`HS_PIPE`、`XC_BK00_06_L` 三项 | **只检查 `HS_PIPE`**（`0x88f4440`） |
| `MHal_GRAPHIC_InitGopPart` | 调 `MHal_GOP_SetPipeDelay`；clock/OSD 等 | **不调用 `SetPipeDelay`**；其余 CTRL0 bit15/MULTI_ALPHA bit10/BANK_FWR bit7/clock/OSD 存在 |
| `mstar_fb_blank` | 直接返回 0 | 增加 `comm` 前缀 `"recovery"` 门控，不匹配 `-EINVAL` |
| `mstar_fb_probe` 的 `GetXCTiming` | 两参数 | **三参数**，第三参数来自 bootarg `GOPDst` |
| `MDrv_GRAPHIC_SetGOPDst` 第二参数 | 常量 `E_DRV_GOP_DST_OP0` | 来自 bootarg `GOPDst` 全局 |
| `_HAL_GOP_SetGwinInfo` 的 CSC bit4 | GPL 版本未见该 CSC 分支 | 在板二进制按 format 跳表写 CSC bit4 |
| `_HAL_GOP_SetGwinInfo` 的对齐 | 先按 `MHal_GRAPHIC_GetPixelModeSupport()` 分 pixel-mode/2-pixel 与 32/bpp 两路 | 在板二进制没有该分支，固定用 `unit=32/bpp` 对齐 |
| `_fb_gwin_update` 的基址 | 源码用 `mstar_fb_fix.smem_start` | 同样是全局 `0x9297ec0`；`pinfo` 参数未使用 |
| `mstar_fb_check_var`/`set_par` | 公式匹配 | 也匹配（set_par 的 line_length 分支通过 `w1` 保留 bpp 值，无 bug） |

---

## 9. 确认等级与待动态验证清单

### 9.1 已确认（代码/运行态）

1. Android Image 内有 built-in `mstar_fb_init`/`probe`/`remove`/`pan_display`/`_fb_gwin_update` 及全部 GOP HAL 符号；`mstar_fb_init` 在 initcall 表中。
2. early_param `recovery_fbaddr`/`MIRROR`/`GOPDst` 的字符串和 setup 函数存在，early 标志=1；各自写入的全局地址已在 §2 列出。
3. probe 的完整调用顺序与指令地址（§2.3），包括 `SetGOPDst`、`GetXCTiming`、`fb_alloc_cmap`、`register_framebuffer`。
4. probe **不调用** `_fb_gwin_update`；`_fb_gwin_update` 只有一个直接 caller（`mstar_fb_pan_display` @ `0x88f2960`）。
5. `_fb_gwin_update` 固定 `clrType=7`；`WinInfo` 的 H/V/Pitch/Addr 计算；地址使用全局 `mstar_fb_fix.smem_start`；MIUSel 0。
6. `SetGwinInfo` 的物理寄存器目标、地址/几何/ring/CSC bit4 行为（含 fmt9 置 bit4、fmt8 不写的跳表）。
7. `IsInit` 只读 `HS_PIPE`；`InitGopPart` 的寄存器写入内容与条件调用；probe 的 `SetGOPDst` 路径会在 IsInit 前写 HS_PIPE。
8. `mstar_fb_pan_display`/`mstar_fb_blank` 的 comm 前缀门控（`strncmp` + `strlen`）。
9. `mstar_fb_set_par` 不写寄存器；fillrect/copyarea/imageblit 为空；`screen_base` 未设置；`mmap` 用 `smem_start+0x20000000`。
10. 在板运行态 GOP0 window0 的 `W_CTRL0=0x4051`、`W_RBLK=0x30244000`、`CSC=0x30`、GOP_MUX=0x81、OSD=0xF800、VOP/Mode1=0xC2；该状态不是 built-in probe/pan 路径可产生的（见 §5.6/§8）。
11. 提供的 `dtb.img` 的 bootargs/memory node 与 Android env 不匹配，不能作为 Android 正常启动 DTB 的证据（不能据此确认/否定保留区）。

### 9.2 推断（需动态确认）

1. built-in fb 的 fbN=0、vendor fbdev 的 fbN≥1（按 init 顺序/注册顺序；未抓 `/proc/fb`、`/sys/class/graphics`）。
2. probe 时 `GOP_MUX` 含 GOP0 → `HS_PIPE` 被写 → `IsInit` 为真 → `InitGopPart` 跳过（依赖 mboot 交接的 `GOP_MUX=0x42` 与 env；运行时 `0x81` 同样成立）。
3. normal 可见 GOP0 window0 由 MI_OSD/HWC 等其它厂商路径写（本报告确认“不是 built-in fb0 的配置”，具体写者见相邻报告 06，未完全闭环）。
4. built-in fb0 的 `fix.line_length` 在 normal 保持模板 7680、`var.xoffset` 保持 1（probe 不调用 set_par、也没有看到 fb core 修改它们的证据）。

### 9.3 未确认（必须动态验证/取新证据）

1. `/proc/fb`、`/sys/class/graphics/fb*/name`、`smem_start`/`virtual_size`/`stride`/`bits_per_pixel`、`/dev/fb*` 列表；built-in/vendor 的实际 fbN。
2. 开机的完整 dmesg（从 0 秒起）中的 built-in `"fb%d: Mstar frame buffer device"`（带颜色/无 `[FBDEV]`）与 vendor `"[FBDEV] ..."` 记录。
3. probe 时刻 GOP_MUX/HS_PIPE 的实际值；用 ftrace/kprobe 记录 `MHal_GOP_SetPipeDelay`、`MHal_GRAPHIC_IsInit`、`MHal_GRAPHIC_InitGopPart` 的调用与返回值。
4. normal 中 `mstar_fb_pan_display`/`mstar_fb_blank` 是否有调用者、`current->comm` 的实际值；`fbcon` 是否绑定、是否调用 pan/blank。
5. normal 是否有进程打开/映射 `/dev/fb0`；HWC/bootanim 是否接触它。
6. Android boot DTB（或 `/proc/device-tree`）中 0x2D100000 的 reserved-memory / memory node；Linux memblock 是否剔除了该区域。
7. 当前 GOP0 window0 的真实写者（MI_OSD LayerCreate/WindowCreate、`/dev/gflip`、bootloader）；0x30244000 的分配来源。
8. `InitGopPart` 是否在真实启动中执行（若执行，`CTRL0 bit15` 何时被谁清、`OSD enable` 各 bit 的来源）。

### 9.4 建议的最小动态验证动作（静态确认后的下一步）

1. 在 Android normal 下执行：
   ```sh
   cat /proc/cmdline
   cat /proc/fb
   ls -l /sys/class/graphics/
   for f in /sys/class/graphics/fb*/name; do echo "$f: $(cat $f)"; done
   ```
   确认 `MStar FB`（无数字）对应哪个 fbN，以及是否有 `MStar FB1` 之类 vendor fb。
2. 开机初期抓 dmesg（不能只抓 late boot；应在 bootloader/内核启动即保存），检索：
   ```text
   Graphic Driver / parsing recovery buffer / smem_start / fb0: Mstar / [FBDEV]
   ```
3. 用 ftrace/kprobe 在 boot 过程中记录：
   - `MDrv_GRAPHIC_SetGOPDst` → `_HAL_GOP_GWIN_SetDstPlane` → `MHal_GOP_SetPipeDelay`
   - `MHal_GRAPHIC_IsInit` 返回值
   - `MHal_GRAPHIC_InitGopPart` 是否被调用
   - `mstar_fb_pan_display` / `mstar_fb_blank` 的调用者与 `current->comm`
4. 读取 `/proc/device-tree` 的 memory/reserved-memory，确认 0x2D100000 的保留；或直接读 Android boot DTB。
5. 取当前 GOP0/GOP1/GOP2 的窗口寄存器（0x1F240600/0x1F240C00/0x1F241200、CSC 0x1F240880/0x1F240E80/0x1F241480、GOP_MUX、OSD enable、`0x1F26216C`）与 `MI_OSD`/HWC 的 trace 同拍，必要时临时改一个已知无关寄存器作写者归因。

---

## 10. 附录：关键函数/指令地址索引

### 10.1 主要函数（VA）

| 函数 | VA |
|---|---|
| `mstar_fb_init` | `0xffffff80090deda0` |
| `mstar_fb_probe` | `0xffffff80090dea00` |
| `mstar_fb_remove` | `0xffffff80088f2720` |
| `mstar_fb_pan_display` | `0xffffff80088f2868` |
| `_fb_gwin_update` | `0xffffff80088f27a8` |
| `mstar_fb_blank` | `0xffffff80088f26d0` |
| `_mstar_fb_mmap` | `0xffffff80088f25f8` |
| `mstar_fb_destroy` | `0xffffff80088f25c0` |
| `mstar_fb_set_par` | `0xffffff80088f20ac` |
| `mstar_fb_check_var` | `0xffffff80088f2258` |
| `mstar_fb_setcolreg` | `0xffffff80088f2140` |
| `mstar_fb_fillrect` | `0xffffff80088f2210` |
| `mstar_fb_copyarea` | `0xffffff80088f2228` |
| `mstar_fb_imageblit` | `0xffffff80088f2240` |
| `_MDrv_GRAPHIC_Init` | `0xffffff80088f29a8` |
| `_MDrv_GRAPHIC_SetHMirror` | `0xffffff80088f29d4` |
| `_MDrv_GRAPHIC_SetVMirror` | `0xffffff80088f2a08` |
| `_MDrv_GRAPHIC_OutputColor_EX` | `0xffffff80088f2a3c` |
| `_MDrv_GRAPHIC_MIUSel` | `0xffffff80088f2a70` |
| `_MDrv_GRAPHIC_SetGOPDst` | `0xffffff80088f2aa4` |
| `_MDrv_GRAPHIC_EnableTransClr_EX` | `0xffffff80088f2ae0` |
| `_MDrv_GRAPHIC_SetBlending` | `0xffffff80088f2b1c` |
| `_MDrv_GOP_SetGwinInfo` | `0xffffff80088f2b68` |
| `_MDrv_GRAPHIC_SetStretchWin` | `0xffffff80088f2bbc` |
| `_MDrv_GRAPHIC_GetXCTiming` | `0xffffff80088f2c18` |
| `_MDrv_GRAPHIC_SetHScale` | `0xffffff80088f2c54` |
| `_MDrv_GRAPHIC_SetVScale` | `0xffffff80088f2ca0` |
| `_MDrv_GRAPHIC_GWIN_Enable` | `0xffffff80088f2cec` |
| `_MDrv_GRAPHIC_UpdateReg` | `0xffffff80088f2d30` |
| `_MDrv_GRAPHIC_SetForceWrite` | `0xffffff80088f2d5c` |
| `MDrv_GRAPHIC_GetPixelModeSupport` | `0xffffff80088f2d88` |
| `MDrv_GRAPHIC_IsInit` | `0xffffff80088f2da4` |
| `MDrv_GRAPHIC_InitGopPart` | `0xffffff80088f2dd0` |
| `_HAL_GOP_Init` | `0xffffff80088f3024` |
| `MHal_GOP_SetPipeDelay` | `0xffffff80088f3214` |
| `MHal_GOP_GetMux` | `0xffffff80088f2e38` |
| `_HAL_GOP_Write16Reg` | `0xffffff80088f2e80` |
| `_HAL_GOP_Read16Reg` | `0xffffff80088f2ed8` |
| `_HAL_GOP_Write32Reg` | `0xffffff80088f2f18` |
| `_HAL_GOP_GetBnkOfstByGop` | `0xffffff80088f2f6c` |
| `_HAL_GOP_SetHMirror` | `0xffffff80088f3344` |
| `_HAL_GOP_SetVMirror` | `0xffffff80088f33e0` |
| `_HAL_GOP_OutputColor_EX` | `0xffffff80088f347c` |
| `_HAL_GOP_MIUSel` | `0xffffff80088f3544` |
| `_HAL_GOP_SetGOPClk` | `0xffffff80088f35d0` |
| `_HAL_GOP_EnableTransClr_EX` | `0xffffff80088f382c` |
| `_HAL_GOP_SetGwinInfo` | `0xffffff80088f3984` |
| `_HAL_GOP_IsVMirrorOn` | `0xffffff80088f3908` |
| `_HAL_GOP_SetStretchWin` | `0xffffff80088f3d40` |
| `_HAL_GOP_SetHScale` | `0xffffff80088f3e60` |
| `_HAL_GOP_SetVScale` | `0xffffff80088f3f40` |
| `_HAL_GOP_GettXCTiming` | `0xffffff80088f4020` |
| `_HAL_GOP_GWIN_Enable` | `0xffffff80088f40f0` |
| `_HAL_GOP_UpdateReg` | `0xffffff80088f41b4` |
| `MHal_GOP_SetForceWrite` | `0xffffff80088f4324` |
| `MHal_GRAPHIC_GetPixelModeSupport` | `0xffffff80088f4424` |
| `MHal_GRAPHIC_IsInit` | `0xffffff80088f4440` |
| `MHal_GOP_SetOSDBEnable` | `0xffffff80088f44c4` |
| `MHal_GRAPHIC_InitGopPart` | `0xffffff80088f4614` |
| `MHal_GOP_SetOcEnable` | `0xffffff80088f47b8` |
| `_HAL_GOP_GWIN_SetDstPlane` | `0xffffff80088f4854` |

### 10.2 关键调用/写入指令（VA）

| 位置 | 作用 |
|---|---|
| `0xffffff80090dea54` | `framebuffer_alloc(0x388, dev)` |
| `0xffffff80090dea74` | 安装 `fbops` 指针 |
| `0xffffff80090dea7c` | 检查 `mstar_fb_fix.smem_start` |
| `0xffffff80090dea94` | `GetXCTiming(&w,&h,gop_dst)` |
| `0xffffff80090deb14` / `0x90deb24` | 复制 var / fix 模板 |
| `0xffffff80090deb50` | `_MDrv_GRAPHIC_Init(GOP0)` |
| `0xffffff80090debdc` | `_MDrv_GRAPHIC_SetGOPDst(0,3,0)` |
| `0xffffff80090dec08` | `MDrv_GRAPHIC_IsInit(0)` |
| `0xffffff80090dec14` | `MDrv_GRAPHIC_InitGopPart(0)`（条件） |
| `0xffffff80090dec50` | `register_framebuffer(fb)` |
| `0xffffff80090dec6c` | `printk` fb%d |
| `0xffffff80088f28bc` | `strncmp(comm,"recovery",strlen(comm))` |
| `0xffffff80088f2960` | `_fb_gwin_update(var,info)`（唯一直接调用点） |
| `0xffffff80088f281c` | `mov w3,#7`（clrType=ABGR8888） |
| `0xffffff80088f2850` | `_MDrv_GOP_SetGwinInfo(GOP0,0,&gi)` |
| `0xffffff80088f2858` | `_MDrv_GRAPHIC_UpdateReg(GOP0)` |
| `0xffffff80088f298c` | pan 首次 `GWIN_Enable(GOP0,0,1)` |
| `0xffffff80088f2994` | pan 首次 `UpdateReg(GOP0)` |
| `0xffffff80088f3c28` / `0x88f3cac` / `0x88f3d18` | SetGwinInfo CSC：fmt9 置 bit4 / 其它清 bit4 / fmt8 打印 |
| `0x88f49d4` | SetDstPlane 内调用 `MHal_GOP_SetPipeDelay` |
| `0x88f467c` | InitGopPart 写 CTRL0 bit15 |
| `0x88f46a4` | InitGopPart 写 MULTI_ALPHA bit10 |
| `0x88f46cc` | InitGopPart 写 BANK_FWR bit7 |
| `0x88f4778` | InitGopPart 调 SetOSDBEnable |

### 10.3 寄存器 bank/地址速查

```text
GOP0 global  : 0x1F240400 (CTRL0) ... 0x1F2405FC (GOP_BAK_SEL)
GOP0 win0    : 0x1F240600 (W_CTRL0)
GOP0 CSC     : 0x1F240800 (matrix) / 0x1F240880 (CSC control bit4)
GOP1 global  : 0x1F240A00; win0 0x1F240C00; CSC 0x1F240E00
GOP2 global  : 0x1F241000; win0 0x1F241200; CSC 0x1F241400
GOP0CLK      : 0x1F201700 ; GOP2CLK 0x1F201704
GOP_MUX      : 0x1F2405F8 ; GOP_BAK_SEL 0x1F2405FC
HS_PIPE      : 0x1F24043C ; MULTI_ALPHA 0x1F2404F0 ; BANK_FWR 0x1F240540
OSD enable   : 0x1F260018 (XC_BK00_06_L)
XC timing    : 0x1F262010/14/18/1C (XC_BK10_04..07)
VOP/Mode1    : 0x1F26216C
fb0 buffer   : 0x2D100000, len 0x7E9000
fb0 mmap bus : 0x4D100000 (0x2D100000+0x20000000)
```

---

### 最终判断（一行）

**built-in `mstar_fb` 在 Android normal 中是一个提前注册的 `MStar FB` fb0（代码路径/启动顺序支持，节点编号待抓取），使用 `0x2D100000` 的 `0x7E9000` recovery 缓冲并完成 GOP0 全局初始化；它的窗口更新只对 `comm` 前缀为 `recovery` 的进程生效，因此 normal 当前可见的 GOP0 window0（format5、`0x30244000`、CSC `0x30`、blend on）不是它配置的，而是非 built-in fb 的其它路径（MI_OSD/HWC 等厂商路径）重写的；built-in fb0 不是 normal UI 的扫描来源。**
