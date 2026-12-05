# 07 · 显示：simple-framebuffer 与 GOP 寄存器

## 现在是什么状态

显示这条线**不写驱动**：面板时序与 TCON 初始化**完全由 bootloader（mboot）完成**，内核只接管一块
已经在扫描输出的显存。证据是内核里几乎没有显示代码 —— `grep -i tcon /proc/kallsyms` 零命中，
`MHal_DIP_*` 只剩一个取时钟的函数；与 cmdline 的 `tcon_type_extend=ST6451D02-5` 一致。
所以路线是 `simple-framebuffer`（fbdev）或 `simpledrm`（DRM）二选一，**DTS 写法完全一样**，
但两者在 7.3 里**互斥**。显存的物理地址从来不在内核里，由 cmdline 交付：
`recovery_fbaddr=0x2D100000`，1920×1080×32 = 8 MB（`0x7E9000` 字节被实际涂满）。
GOP 寄存器已经有**运行态全量快照**（3 idx × 16 bank × 256 off，**1241** 个非零）和一份
可机检的**黄金状态**。⚠ 但"用屏幕颜色判读启动进度"这条通道**已被作废两次**（见 §5），
而且 **recovery 槽里根本没有显示**，所以不要再用颜色当判据。

---

## 1. 显示硬件分工

| 项 | 事实 |
|---|---|
| 链路 | **V-by-One HS 的上游变体**：SoC 内置 TCON，**直出面板**（`tcon_type_extend=ST6451D02-5`） |
| TCON | **bootloader 配好**，内核零符号 ⟹ 不需要写 panel 驱动、不需要 `panel-simple`、不需要 OF graph |
| 显存 | `recovery_fbaddr=0x2D100000`，8 MB，1920×1080 |
| 像素格式 | **每像素一个 32 位字，但有效颜色只在低 16 位（RGB565）**；GOP 报的是 `a8r8g8b8` |
| 背光/GOP | **recovery 路径下没有初始化**（见 §5.4） |

**电视整机与开发板的结构差异**（这解释了很多"为什么没有驱动"）：
开发板是 `SoC → 面板`；电视整机是 `SoC → TCON → 面板`，TIMING（HS/VS/DE/像素时钟）由 TCON 产生，
SoC 只负责"喂像素"。所以**面板时序永远不用内核管**，但 **TCON 必须由 bootloader 初始化**，
否则内核接管时没有扫描输出 —— 这正是 `simple-framebuffer` 契约成立的前提。

---

## 2. DT 绑定（官方条款，逐条核对过）

本树 `Documentation/devicetree/bindings/display/simple-framebuffer.yaml` 原文：

> A simple frame-buffer describes a frame-buffer setup by firmware or the bootloader,
> **with the assumption that the display hardware has already been set up to scan out
> from the memory pointed to by the reg property.**

| 条款 | 要求 | 我们的现状 | 合规 |
|---|---|---|---|
| 位置 | "must be sub-nodes of the **chosen** node" | **已从根节点移入 `/chosen`**（并补 `#address-cells/#size-cells = <2>`） | ✅ |
| 命名 | "must be named `framebuffer@<address>`" | `framebuffer@2d100000` | ✅ |
| `reg` | framebuffer 内存位置与大小 | `<0 0x2d100000 0 0x7e9000>` = 1920×1080×4 | ✅ |
| `format` | 11 种枚举之一 | `"a8r8g8b8"` | ✅ |
| `stdout-path` | 要当 LCD 控制台"就应该"指向它 | 指向 `serial0:115200n8`，**故意不动** | ✅ 合规但非 fbcon 入口 |
| `width/height/stride` | 可选 | `1920/1080/7680` | ✅ |

**`format` 的完整枚举**（纠正过一条旧记忆 —— 不是"只允许 `r5g6b5`/`a8b8g8r8`"）：

```
a1r5g5b5  a2r10g10b10  a8b8g8r8  a8r8g8b8  r5g6b5  r5g5b5a1
r8g8b8    x1r5g5b5     x2r10g10b10  x8r8g8b8  x8b8g8r8
```

`a8r8g8b8` = `d[31:24]=a, d[23:16]=r, d[15:8]=g, d[7:0]=b`。

### 2.1 `stdout-path` 不要改成 framebuffer（一条写过又收回的建议）

DTS 里一直是 `stdout-path = "serial0:115200n8"`。**不能改成指向 framebuffer**，因为
**`earlycon` 靠它推断用哪个串口**（bootargs 里写的是裸 `earlycon`，不带参数）。
而 fbcon **不**依赖 `stdout-path` —— bootargs 里已经有显式 `console=tty0`，
`FRAMEBUFFER_CONSOLE` 会把控制台绑到第一个注册的 framebuffer 上。
⟹ **保持指向串口是对的**。这条从"待办"降级为"已合规"。

### 2.2 为什么"位置合规"重要（不只是"能跑"）

根下的节点走 `of_platform_default_populate` 常规路径，arm64 DT 系统上通常也能创建出 platform
device，但**不会 `sysfb_disable()`**，且违反绑定 ⟹ 上游 review 会打回。
改动的性质是**消除潜在歧义 + 对齐上游，不是修 bug**。

### 2.3 `simplefb` 与 `simpledrm` 的差别（7.3）

| 项 | `simplefb`（fbdev） | `simpledrm`（DRM） |
|---|---|---|
| 路径 | `drivers/video/fbdev/simplefb.c` | `drivers/gpu/drm/sysfb/simpledrm.c`（**已从 `tiny/` 搬走**） |
| 配置 | `CONFIG_FB_SIMPLE` | `CONFIG_DRM_SIMPLEDRM` |
| 互斥 | `depends on !DRM_SIMPLEDRM` | — |
| DT 匹配 | `compatible = "simple-framebuffer"` | **同一个** |
| 依赖 | `FB` | `DRM && MMU` |
| 同目录兄弟 | — | `ofdrm`（**PPC 专用**，arm64 用不上，`depends on PPC`）、`efidrm`、`vesadrm`、`corebootdrm` |

**4.19 的创建路径不同**：4.19 是 `simplefb_init`（`fs_initcall`）**自己**遍历 `/chosen` 建 device；
7.3 是 **of core** 在 `of_platform_default_populate_init` 里用
`of_get_compatible_child(of_chosen, "simple-framebuffer")` 建，并顺手 `sysfb_disable(NULL)`。

⚠ **一处已撤回的候选改动**：想在 4.19 上开 `CONFIG_FB_SIMPLE=y` 拿到文字通道 —— **撤回**。
4.19 只用 mboot/ATF 交过来的 DTB（`setup_machine_fdt(__fdt_pointer)`，厂商改造版
**没有 appended-DTB 分支**，`CONFIG_ARM64_APPENDED_DTB` 不存在），而**那个 DTB 是厂值的**，
里面**没有** `simple-framebuffer` 节点 ⟹ `simplefb` 的 `of_match` 没有节点可匹配，开了也没用。
真要做，得同时改厂值 DTB，那就把"验颜色"和"改 DTB"两个变量绑在一起了。
另外 `simplefb_init` 在 `fs_initcall`，比 `setup_arch` 晚得多，**覆盖不到 `create_init_idmap`**
⟹ 即使打通文字通道，**颜色对 7.3 那个失败点仍然不可替代**。

---

## 3. GOP 寄存器地图（运行态实测）

采集方法：**调用厂商自己的访问器**，不猜地址。

```
MHal_GFLIP_ReadGopReg(u8 idx, u16 bank, u16 offset, u16 *out)
```
签名依据：函数开头 `cmp w19, #2; b.hi <清零点>`（idx 上限 2）、`uxth w20, w1`/`uxth w21, w2`
（bank/offset 是 16 位）、错误路径 `strh wzr, [x3]`（第 4 参是 u16 输出指针）。

范围：`idx 0..2 × bank 0..15 × offset 0..255`，共 6144 个 16 位寄存器。
原始数据两份：`probeD.out`（8 bank，864 条）与 **`probeD16.out`（16 bank，1241 条，以它为准）**。
⚠ 这两份 dump 已移到仓库外 `~/coding/m7642-attic/`（见 [08](08-hardware-misc.md) 的 paths）。

### 3.1 覆盖面（8 bank 那次）

| idx | b0 | b1 | b2 | b3 | b4 | b5 | b6 | b7 | 合计 |
|---|---|---|---|---|---|---|---|---|---|
| 0 | 56 | 47 | 74 | 49 | 39 | 67 | 39 | 40 | **411** |
| 1 | 49 | 39 | 67 | 39 | 40 | 36 | – | – | **270** |
| 2 | 39 | 40 | 36 | – | – | 14 | 23 | 31 | **183** |

三个 GOP 索引的足迹明显不同（idx1 只到 bank5，idx2 缺 bank3/4 但有 bank6/7）
⟹ 与"三个显示平面（主视频 / OSD / 光标）"的布局吻合。

扩到 16 bank 后，bank 8–15 依然大量非零：

| bank | 8 | 9 | 10 | 11 | 12 | 13 | 14 | 15 |
|---|---|---|---|---|---|---|---|---|
| 非零数 | 71 | 22 | 31 | 35 | 61 | 85 | 37 | 39 |

bank 8 的内容（`0019 004e 000a 004d 002c 00fd 0001 003f` 循环重复）与 bank 5 的前 16 个寄存器
**完全一致** ⟹ 同一种"调色板/查找表"结构被映射在多处，不是独立控制寄存器。

### 3.2 能确认含义的寄存器（idx0 bank0 是主力窗口）

| 偏移 | 值 | 含义 |
|---|---|---|
| off 48 | `0x03c0` = 960 | 水平起点（1080p 居中窗口的一半） |
| off 49 | `0x0438` = **1080** | 高度 |
| off 133 | `0x0780` = **1920** | 宽度 |
| off 136 | `0x0438` = **1080** | 高度 |
| off 137 | `0x0780` = **1920** | 行跨距 |
| off 12 / 13 | `0x3fff` / `0x0fff` | 16383 / 4095，坐标或掩码上限 |
| off 67–70 | `3210 7654 ba98 fedc` | 递增图案，典型的**测试图案/默认填充色** |

bank1 里同一组几何再出现一次（off 5 = 1920、8 = 1080、9 = 1920）⟹ **源窗口与目标窗口各存一份尺寸**。
`off48 = 960` + 宽度 1920 ⟹ 窗口中心在 1920 = 1080p 的半宽 ⟹ 这是一个**居中、全屏**的窗口。

**另一个入口（idx0，bank 0..3，offset 0..15）** 也读到过一组值：

```
-- bank 0 --   -- bank 1 --   -- bank 3 --
00: 4018       00: 4051       00: c008
01: 0002       01: 2000       01: 4002
05: 0000       05: 0780 ←1920 03: 3a07
08: 00ba       08: 0438 ←1080 05: 80ff
12: 3fff       09: 0780 ←1920 08: 40be
13: 0fff       10: 80ff
```
bank 2 是 8 个值的两遍重复（`fc 88 f2 75 1b fe f7 49`），像色彩键或调色板。

### 3.3 帧缓冲地址**不在** GOP 窗口寄存器里（已定论）

按 16 位半字拆（`0x2D10`/`0x0000`）、按 4K 页（`0x2D100`）、按 64K（`0x2D10`）、
`0xD100`（addr>>4 低半字）、`0x002D`（addr>>8 高半字）在全部 16 个 bank 里搜 —— **零命中**。

`MHal_GFLIP_GetGopDst(0)`/`(1)` 都返回 `2`（状态码，不是地址）；`MHal_GFLIP_GetFrameIdx(0)` 返回 `0`。

⟹ **GOP 的目标地址不是以绝对物理地址形式存放在这 16 位寄存器空间里**：要么由内核在 RAM 里的
描述符结构维护、只在 flip 时写进另一个块，要么放在 16 位访问器够不到的位置。
**这一项就此打住** —— `recovery_fbaddr=0x2D100000` 已在 cmdline 里，`fb0` 正常工作，
对 simplefb 方案**没有影响**。

### 3.4 黄金状态（可机检的基线）

连采三份（`baseline-2026-11-17`、`t2`、`t3`）算出 **38 个易变寄存器**：

- `0x00ba` ↔ `0x40ba`（bit14 翻转）—— 忙/就绪标志，出现在很多 bank；
- `0x2f10` ↔ `0x2f9a` —— 某个计数器或校验值，多个 idx/bank 同步变化；
- idx2 bank13/14 上 `0x07f4 → 0x07e8 → 0x07dc`（每轮减 12）—— 递减计数，像 OSD 动画或时钟。

排除这 38 项后，三份快照**完全一致**（各 **1205** 个寄存器）：`added 0 / removed 0 / changed 0`。

```
baseline: 1205 regs   current: 1205 regs   (ignoring 38 volatile)
identical (static registers)
```

⟹ `artifacts/snapshots/baseline-2026-11-17.txt` 就是**黄金状态**：以后自己写 GOP 初始化，
刷进去后采一份快照、跑一次 `gop-diff.sh`，就知道配得对不对，**不用靠人眼看屏幕**。

| 工具 | 作用 |
|---|---|
| `tools/host/gop-snap.sh <label>` | 现场采一份，存 `artifacts/snapshots/<label>.txt` |
| `tools/host/gop-diff.sh <基线> <当前>` | 按 `idx bank off` 对比，输出 added/removed/changed |
| `tools/host/gop-volatile.sh <快照...>` | 从多份快照算易变清单 |

模块侧是 `probes/probeS/`，参数化（`idxmax`/`bankmax`/`offmax`/`out`），改范围不用重编译。
⚠ 快照依赖厂商的 `MHal_GFLIP_ReadGopReg`，**只在跑厂商内核时有意义**；主线内核下要采同样的数据
得自己实现读寄存器 —— 那时候比的才是真正的移植成果。

### 3.5 读寄存器的三条边界（都实测过）

| 通道 | 能力 |
|---|---|
| `kallsyms_lookup_name`（导出，CRC `e007de41`） | ✅ 解析任意**函数**符号；❌ **数据**符号全返回 0（`# CONFIG_KALLSYMS_ALL is not set`） |
| `/proc/iomem` | ❌ **MStar 的外设没有注册到 iomem**，全是硬编码地址 ⟹ 拿不到任何外设基址 |
| 反汇编 | ✅ 拿数据符号地址只能靠它：读函数机器码，解码 `adrp` + `ldr` |

`/proc/iomem` 全部内容（全能力 root）：

```
20200000-417fffff : System RAM
  20280000-2121ffff : Kernel code
  213a0000-217d0fff : Kernel data
41900000-419bffff : persistent_ram ×4
54400000-9d9fffff : System RAM
180000000-1bfffffff : System RAM
ffffff800a340000-ffffff800a343fff : mali.0
```

**安全边界**：这一整轮只做 **MMIO 读**，设备全程存活（`/proc/uptime` 连续）。
**读错地址在这个 SoC 上不会挂总线，只有写寄存器才危险。**
⚠ 但 `ladder.S` 关 16 个 bank 使能位（`0x1f240400` 起、步长 `0x200`、跳过 bank1）属 **MMIO 盲写**，
违反纪律 —— 而 bank 数量与布局**未验证**，既可能写坏别的寄存器，也可能就是"屏幕不亮"的原因。

---

## 4. 一个必须先知道的陷阱：`module_init` 从不执行

**这条推翻了"L1 已打通"的早期结论。** 现象：任何模块 `insmod` 都返回 0、`/proc/modules` 里是
`Live`，但模块里的 `printk` 从不进 dmesg，`filp_open` 也不创建文件 —— **代码根本没跑**。

一比特判定：让 `module_init` 直接 `return -EIO`，模块依然 `Live`（这个 ROM 的加载器忽略了
init 的返回值）⟹ 返回值不能当信号。真正的证据在 ELF 里：

| 项 | 我们的模块 | 厂商模块（`devnode.ko`） |
|---|---|---|
| `.gnu.linkonce.this_module` | 0x300 | 0x300 |
| `mod->init` 重定位偏移 | **0x158** | **0x160** |
| `mod->exit` 重定位偏移 | 0x2e8 | 0x2e8 |

**`struct module` 的布局差了 8 字节**。内核在 `0x160` 读到 NULL ⟹ `do_init_module()` 直接跳过
初始化，模块照样挂进链表显示为 Live。`CONFIG_MODULE_SIG` 与 `CONFIG_UNUSED_SYMBOLS` 两边都关
⟹ 差别来自 TCL 私有树对 `struct module` 的改动，**不是靠改 config 能对齐的**。

**规避办法（已验证）**：**把探针代码放进 `module_exit`，用 `rmmod` 触发** —— `exit` 的偏移是对的。

```sh
/vendor/bin/busybox insmod /data/local/tmp/probe.ko   # init 空转
/system/bin/rmmod probe                               # 真正执行探针
```

⚠ 工具选择：`busybox insmod` 正常、**`toybox insmod` 会让内核自旋**；`rmmod` 正好相反，
**必须用 toybox 的 `/system/bin/rmmod`**。

**输出通道**：`printk` 完全不可用（`console=ttyS0,115200` 而串口没有对端，且模块 printk 连
dmesg 都进不去）⟹ 用内核里直接写文件：

```c
f = filp_open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
kernel_write(f, buf, len, pos);   /* 4.9 的第 4 个参数是 loff_t，不是指针 */
filp_close(f, NULL);
```
生成的文件是 0600 root，取回前要 `chmod 644`。

**⟹ 这套工具适合"侦察"，不适合承载常驻驱动**（要跑常驻驱动必须自己编内核）。

---

## 5. 颜色判读这条通道：两次作废，别再用

### 5.1 显存只认低 16 位

那块 buffer 是 8 MB、每像素一个 32 位字，**有效颜色只在低 16 位（RGB565）**。所以一个颜色要写成
`c | c<<16`（与内核 `m7642_beacon` 的 `and/lsl/orr` 一致）：

| 颜色 | RGB565 | 写进内存的 32 位字 |
|---|---|---|
| 蓝 | `0x001F` | `0x001F001F` |
| 黄 | `0xFFE0` | `0xFFE0FFE0` |
| 白 | `0xFFFF` | `0xFFFFFFFF` |
| 红 | `0xF800` | `0xF800F800` |
| 绿 | `0x07E0` | `0x07E007E0` |

⚠ 按 32 位 ARGB 写会**让判读整体反向**："蓝"变纯黑（`0x00FF0000` 低半字是 `0x0000`）、
"黄"变纯白（`0x0000FFFF` 低半字是 `0xFFFF`）⟹ 黑读成"没被进入"、白读成"`primary_entry` 跑到了"。

### 5.2 洋红 = 缺绿（这是诊断信号，不是我们的颜色）

```
洋红 / 品红 / magenta = R=255, G=0, B=255 ；RGB565 = 0xF81F ；ARGB8888 = 0xFF00FF
```
**R 和 B 都满、G 归零。** 业界标准结论："green drops out and red and blue remain"
（来源：screendefect.com / screentester.io / screenissues.com / monitormaven.com 的 VGA 绿针脚案例）。

**关键：`0xFFFFFFFF`（全 1）在任何 bpp、任何位序下都是白，不可能是洋红。**

| 轮次 | 涂的值 | 屏幕 | 洋红是谁 |
|---|---|---|---|
| `rung0`/`rung1` | `0x07FF07FF` | 洋红 + 碎竖纹 | **不是我们的**。低半字 `0x07FF` = **青**，青色从未出现 ⟹ 涂色没留下痕迹 |
| `white-halt` | `0xFFFFFFFF` | 洋红 + 稀疏白点 | 低半字 `0xFFFF` = 白，方向对；但只有稀疏点 |

⚠ **2026-11-20 更正**：曾写"`0x07FF07FF` 按 ARGB8888 拆是洋红，所以那是我们涂的" ——
**那一格作废**，与"面板只取低 16 位"的实测矛盾。
⟹ **"洋红"没有唯一含义**：既可能是 mboot 的 logo，也可能是"涂了一半、另一半留着 mboot 内容"。
这正是"洋红时而被读成内核没进来、时而被读成跑到某级"的根源。

**白点这条反证很有价值**：白点是**完整的白**（R=G=B 全满）⟹ 白点处的绿色通道是通的
⟹ **不是物理链路单通道损坏**，而是"大部分位置缺绿、少数位置完整"。
按 15×15=225 点算，完整数据只占 `225 / 2,073,600` = **0.011%**
⟹ **这么低的比例不可能是颜色/格式问题，只能是"地址 / 覆盖"问题。**

### 5.3 判据本身的作废史

| 时间 | 结论 |
|---|---|
| 11-18 11:05 | 有效颜色只在低 16 位；涂 `0x7E9000`（8 MB）→ **整屏纯蓝**；涂 4 MB → **蓝粉相间竖条纹** ⟹ "涂满就纯色，涂一半就有一半留着 mboot 的粉色，再被面板非线性扫描打散" |
| 11-18 11:08 | 同一镜像连续上电 7 次，屏幕从"蓝粉竖条"变到"纯粉底"，设备始终卡死 ⟹ **我们改 GOP 与 mboot/GPU 的显示配置存在竞争，谁最后写赢是随机的**；**判据改为"设备会不会卡死"** |
| 11-20 | 又拿屏幕当主判据 ⟹ 连续 4 次刷机的读数**全部无效**，只剩一条成立：4 次都 ping 不通、adb 空、不自动重启 ⟹ 设备卡死 ⟹ **内核确实执行了**（mboot 只在加载/跳转失败时 fallback） |

**"7.3 整屏纯色"不等于"4.19 也应该整屏"**：

- 7.3 的 `m7642_beacon` **不碰控制字**，只 steer 八个窗口的 `STR_L/H/EX`，步进 `0x40`，涂满 `0x7E9000`；
- 4.19 的 `ladder.S` **先对 `0x1f240600` 做控制字 read-modify-write**（强制 `bits[7:4]=1`、`bit0=1`），
  再 steer，另有 `disable every other window group` 循环。

⟹ 两者**不是同一套涂色逻辑**，互不蕴含。这条差异此前从未被当成变量看过。
`m7642-dtb.S` 的注释还记着：**步进 `0x80` 会让"只有 window 0 被 steer，显示为 bootloader 的
recovery 位图上刷了一小块颜色"** —— 正是看到的形态。

### 5.4 ★ recovery 槽里**没有显示**

2026-11-21 00:53，`/cache/recovery/last_log` 明确记录原厂 recovery 执行了
`-- Wiping data... / Formatting /data... / Data wipe complete.`，`/data/app` 时间戳随之变更
—— **它在跑，但屏幕上什么都没有**（用户每次进 Android 都只看见 logo，从未见过 recovery 界面）。

⟹ **recovery 路径下 GOP/背光没有初始化**，或初始化了但不显示 UI。
**后果很重**：那一刻的"屏幕上没有颜色"**全部不能作为判据**，因为那个阶段屏幕本来就不亮。
11-18 定下的"只认整屏纯色"在**recovery 槽**上从根上不成立。

⚠ 与 11-19 记录（`ladder9.img` → 亮绿 `0x07E0`）冲突，两种可能**目前无法区分**：
① 11-19 那次是从运行中的 Android 直接 warm reboot 进 recovery（GOP 已被 Android 配好、mboot 沿用）；
现在每次 `adb reboot recovery` 都**先回待机**（PM51 切电），按键后是 cold boot，GOP 从零初始化；
② 11-19 的记录本身有问题。

⟹ **下一步必须先解决"recovery 模式下能不能有显示"**，否则任何屏幕实验结果都不可读。

### 5.5 换到 boot 槽做涂色（附一个真实的脚本 bug）

| 依据 | 强度 |
|---|---|
| **boot 路径屏幕一定亮**（每次开机必出 logo） | 实测（人眼，多次） |
| **mboot 不校验内核内容**（签名/哈希/AVB/CRC 全排除） | 实测 |
| boot 槽坏了要 U 盘救（boot 是正常启动路径，没有 BCB 兜底） | 推论 |

原厂 boot 镜像实测：`code0 91005a4d`（`add`，不是分支）、**`code1 143e7fff` = `b 0xfa0000`**、
`text_offset 0x80000`、`image_size 0x1551000`、`kernel_size 0x12d4a00`、`ramdisk_size 0`。
⟹ **探针跑完必须跳回 `0xfa0000`**（TCL/MStar 的 vendor 入口），跳 0 会落进 `text_offset` 数据区。

**首轮"全程黑屏"是脚本 bug，不是涂色失败**：`mk-boot-beacon.py` 约定"探针最后一个 word 是占位
分支"，但 `ladder.S` 在它后面又放了 `"M76E"` 结束标记 ⟹ patch 覆盖的是标记，占位符 `b .` 原样留着
⟹ 探针在 HOLD 8 秒后**落进死循环**，永不跳回 `0xFA0000`，mboot 等不到内核起来就超时回待机。
已修：脚本加断言"blob 最后 4 字节必须是 `0x14000000`"。**走 boot 槽必须先去掉那个 `M76E` 标记。**

**纯延时探针**（`probes/delay/delay.S`，`DELAY=10`）是更干净的下一步：只 `mrs CNTFRQ_EL0`/
`CNTVCT_EL0` + 循环 + `b 0xFA0000`，**不碰 GOP、不写内存、不用栈**。
判读：有 logo + 整体慢 10 秒 + 正常进 Android ⟹ 注入与返回都成立。
（**为什么用延时不用死循环**：boot 路径的 mboot 命令里没有 `wdt_enable`，
死在那里就是 U 盘，不是 warm reset；而延时只读系统寄存器，不访存，不会 fault。）

---

## 6. 复现流程（厂商内核里侦察）

```sh
# 1. 构建（设备原始 .config + 合成的 Module.symvers）
CROSS=$HOME/coding/m7642-build/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-
make -s -C kernel_mstar-main O=$PWD/modtest2/out ARCH=arm64 CROSS_COMPILE=$CROSS \
     M=$PWD/probe8 modules

# 2. 推送并运行（init 空转，rmmod 触发 exit）
adb push probe8.ko /data/local/tmp/
adb shell 'echo "sh /data/local/tmp/runprobe.sh probe8" > /data/local/tmp/tvroot.cmd'
adb shell '/factory/su -p -c "cat /data/local/tmp/tvroot.out"'
adb pull /data/local/tmp/probe8.out

# 3. 反汇编（解签名 / 找基址）
python3 tools/host/disasm_probe5.py
```

`runprobe.sh` 封装了「`rmmod` → `insmod` → `rmmod` → `chmod`」这套动作。
`gop-snap.sh` / `gop-diff.sh` 的用法见 §3.4。

---

## 7. 方法论：无串口、输出不可靠时怎么往前走（外部对照）

**信标成本/有效性矩阵（含本机实测结论）**：

| 信标 | 别人怎么用 | 在我们这台机器上 |
|---|---|---|
| GPIO 点灯 | 翻 GPIO，示波器看 | **不可用**（需要物理接触焊点，不拆机） |
| JTAG/SWD + OpenOCD | 断点、单步 | **不可用**（不拆机；SoC 侧引脚是否引出未确认） |
| **PSCI SYSTEM_RESET** | `smc #0`，`x0=0x84000009` | **已试，无效**（`smc` 返回，不重启；`brk #0` 也不触发） |
| 看门狗超时 | 执行到某点后停止喂狗 | **boot 路径上没有布防的狗**（唯一布防点是 CMD25 写 eMMC；`HAL_WDT_Start` 是空实现 `return 1`） |
| **屏幕像素** | 把 fb 填成纯色 | **唯一可用**，但判据已被作废两次（§5） |
| ramoops / pstore | 崩溃时存 dmesg | 可用，但**抓不到"没进内核"** |
| 哨兵内存字 | 写魔数，重启后读 | 可用（`"M764"`/`0x4D373645`） |

⟹ 四条常规替代通道里有三条被硬件/固件条件物理堵死，第四条（pstore）覆盖不到 `setup_arch` 之前。
**所以"用颜色"是硬约束，不是偷懒** —— 但**判读纪律**才是真正的瓶颈。

**无串口时最大的风险不是"看不见"，而是"看见了但记错了"**：四版**逐字节相同**的着色镜像，
一次整屏绿、三次花屏/条纹；"屏幕上还是 logo"其实一直有洋红（被误记成 logo）。
⟹ 判读规则必须写死成表，且每次只能断言"整屏纯色"这一个二值量。

**同类项目的共同套路**（linux-chenxing 的 MStar/SigmaStar 主线化、SDM845 mainlining wiki）：

1. **先把"能看见字"当第一优先级**，为此可以牺牲别的（我们换成"能看见颜色"）；
2. **从活体/固件里挖常量，不猜寄存器** —— 不猜地址，调用厂商自己的访问函数当 oracle；
3. **分轮提交**，每轮只加一个子系统，每轮都要能启动到用户空间（我们的 ladder 同构）；
4. **用对照组成立因果** —— `原厂内核 + 同一个 slot2 探针 = 变红` vs `我们的镜像 + 同一个 slot2 = 卡住`
   是整条线上信息量最大的一次观测。

**方法可借，代码不可借**：型号相邻 ≠ 可复用（USB/GOP/SMP 全是"m7322 的偏移在 m7642 上不成立"）。
linux-chenxing 的 Round 1 是 UART console，**我们做不到** ⟹ 我们的 Round 1 必须换成
"屏幕纯色 + 哨兵字"，这解释了为什么我们的梯级比他们多、每级信息量比他们少。

`0x2D100000` 在 `grep -i tcon /proc/kallsyms` 里查不到任何东西，**不是找错了地方**，
而是 framebuffer 的物理地址本来就不在内核符号表里（必须由 bootloader 交付）。

---

## 8. 2026-12-05 现场复位：**面板根本没有在扫 `0x2d100000`**

上一节之前的所有推演都建立在一个未验证的前提上：*"mboot 配好了 TCON，并且正在扫 `0x2d100000`"*。
这一轮用一个二值实验把它推翻了。**结论：内核侧全对，硬件侧那块显存不是面板在看的那块。**

### 8.1 内核侧：全部 OK（`base003` 原样复跑，未改任何一行）

```
[    0.069619] simple-framebuffer chosen:framebuffer@2d100000: framebuffer at 0x2d100000, 0x7e9000 bytes
[    0.069637] simple-framebuffer chosen:framebuffer@2d100000: format=a8r8g8b8, mode=1920x1080x32, linelength=7680
[    0.074297] simple-framebuffer chosen:framebuffer@2d100000: fb0: simplefb registered!
[    0.069868] Console: switching to colour frame buffer device 240x67
```

| 项 | 值 |
|---|---|
| `/proc/fb` | `0 simple` |
| `fb0/{name,virtual_size,stride,bits_per_pixel}` | `simple` / `1920,1080` / `7680` / `32` |
| `vtcon1`（frame buffer device） | `bind=1` |
| 走哪条路 | **fbdev `simplefb`**（`CONFIG_FB_SIMPLE=y`；`CONFIG_DRM_SIMPLEDRM` 仍是 `n`）|

**而且 fbcon 真的在往那块内存里画**：直接读 PA `0x2d100000` 的前 512 KB，只有两个 32 位值 ——
`0xff000000` 占 95.82%，`0xffaaaaaa` 占 4.18%（VGA 浅灰字 + 黑底）⟹ 文字确实写进去了 ✓

### 8.2 决定性的一步：整块填白，屏幕不动

1. `echo 0 > /sys/class/vtconsole/vtcon1/bind`（先让 fbcon 停手）
2. 用 `dd of=/dev/fb0` 把 **8 MB 全填 `0xff`**，回读 `0x2d100000` 已确认全 `ff`
3. 人眼：**画面一帧都没变**，还是那块"上半 logo、下半雪花"的旧图

⟹ 面板**没有在扫** `0x2d100000`（或者根本没在扫）。

### 8.3 GOP 窗口是"配好了但没在跑"

用 `/dev/mem` mmap 采 `0x1f240000` 起 4 KB（2048 个 16 位寄存器），与 Android 黄金态
`artifacts/gop-1f240000.txt` 对比：

* 只有 **90** 个 16 位寄存器不同（≈4%），**几何全部相同**（`0x03c0`=960、`0x0438`=1080、`0x0780`=1920 ×2）
* 相隔 2 s 采两份 64 KB，只有 **3** 个 word 变化（`+0x0420` 的 bit14 busy 位、`+0x780c`、`+0x7ec0`），
  **没有任何 60 Hz 帧计数器在走** ⟹ 显示器这条通路当时基本是静止的

### 8.4 显存到底在哪：mboot 自己的 env 里写着

`tools/host/boot-file.sh --env` 读出的 mboot 环境变量（`~/coding/m7642-build/logs/boot-file/primary.bin`）：

| env | 值 | 含义 |
|---|---|---|
| `MI_AN_RECOVERY_BUF_ADR` | `0x2D100000` / `0x2000000`（32 MB）| `recovery_fbaddr` 指的就是这块 |
| `MI_GOP_GWIN_RB_ADR` | `0x2D100000` / `0x1000000`（16 MB）| GOP 的 GWIN ring buffer，**同一个基址** |
| **`MI_BOOTLOGO_BUF_ADR`** | **`0x24E00000` / `0x1000000`（16 MB）** | **开机 logo 缓冲** |
| `BootlogoFile` | `/tclconfig/ffalcon/boot0.jpg` | logo 是 JPEG，由 mboot 解码进上面那块 |
| `bootlogo_gopidx` | `2` | 用 GOP idx 2 显示 logo |
| `bootargs`（厂商）| `delaylogo=true … recovery_fbaddr=0x2D100000 … GOPDst=3` | |
| `bootcmd` | `mmc read.p 0x23000000 dtb 0x100000; mmc read.p 0x25000000 boot 0x2000000; bootm 0x25000000` | 正常启动路径 |
| `recoverycmd` | `mmc erase.p misc; mmc rescan; ext4load mmc 0:26 0x45000000 /local/root/boot/our.img; run stagecmd; bootm 0x45000000` | **我们每次启动走的就是这条** |

`/vendor/tvconfig/config/dfbrc.ini`（Android 侧读到的）：

```
DFBRC_MST_MIU0_CPU_OFFSET = 0x20000000;   ← GOP 的地址是 MIU 相对偏移，不是裸物理地址
DFBRC_MST_MIU1_CPU_OFFSET = 0xA0000000;
DFBRC_MST_MIU2_CPU_OFFSET = 0xE0000000;
DFBRC_PIXELFORMAT        = "ARGB";
DFBRC_MST_GOP_COUNTS = 3;   DFBRC_MST_GOP_DSTPLANE_0/1/2 = 2 / 2 / 0;
DFBRC_MUXCOUNTS = 5;        DFBRC_LAYERCOUNTS = 5;
```

⟹ 这解释了 §3.3 为什么在 GOP 窗口里搜不到 `0x2d10xxxx`：**GOP 的地址字段是 MIU 相对偏移**
（`0x0d100000` = `0x2d100000 - 0x20000000`）。但把 `0x0d100000` 拿去搜我们的 64 KB 和 Android 的 4 KB
**同样零命中** ⟹ 目标地址不在这 16 位访问器够得到的窗口里，这条线索到此为止。

### 8.5 新结论（本轮最重要的三句话）

1. **`0x2d100000` 不是面板在扫的那块**（填白实验直接判定）⟹ simplefb 再正确也点不亮屏幕。
2. **我们从不走 `bootcmd`，只走 `recoverycmd`**（`boot-file.sh` 就是这么设计的）⟹
   mboot 的"正常启动路径"里的显示初始化（logo 解码 + GOP 显示）从来没有被执行过。
3. 屏幕上那张"半 logo / 半雪花"是**上一次被驱动过时留下的静态画面**（跨多次冷启动不变），
   不是我们这次启动画的。

**⟹ 下一步的候选（按风险排序）**：
* **A（最省事，先做）**：把 `MI_BOOTLOGO_BUF_ADR`（`0x24E00000`，16 MB）当成显存 —— 先只读 dump 它，
  看里面是不是"上半 logo、下半雪花"；若是，说明面板扫的就是它，只要在 DTS 里给它 `no-map` 保留区
  并把 `simple-framebuffer` 指过去，fbcon 就能直接画在电视上 ✓
* **B**：让 mboot 在 `recoverycmd` 这条路上也做显示初始化（env 里加命令，env 有回滚副本）
* **C**：改走 `bootcmd`（把我们的镜像塞进 boot 槽）—— 显示一定活，但 boot 槽没有 BCB 兜底，
  坏了要走 U 盘强刷（`RESCUE-CARD.txt`，约 1 分钟）

### 8.6 本轮新增的两个工具与一条新坑

| 工具 | 用途 |
|---|---|
| `tools/host/mmio-dump.c` | `/dev/mem` **mmap** 读物理内存（只读），输出 probeRW 同格式 hexdump |
| `tools/host/mmio-read.sh <addr> <len> <label>` | 编译→scp→读→存 `artifacts/mmio/<label>.txt` |

**为什么不能用 `read()`**：arm64 的 `xlate_dev_mem_ptr()` 是 `__va()` + `copy_from_kernel_nofault`，
而 `0x1f240000`（MMIO）和 `0x2d100000`（`no-map` 保留区）都不在线性映射里 ⟹ `pread()` 一律 `EFAULT`
（实测两者都是 "Bad address"）；`mmap()` 走 `remap_pfn_range`，不受此限 ✓

⚠ **新坑（2026-12-05 实测）**：**盲读大范围 MMIO 会把整机读死**。
`0x1f000000` 起 8 MB 的 dump 在 `0x1f01a2e0` 处把板子挂死（最后一行是 `0x1f01a2d0`），
需要 `powercycle` 才回来。所以 §3.5 那条"读错地址不会挂总线"**只对已知窗口成立**，
范围要一个一个窗口地加，别一把梭。
