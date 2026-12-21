# CLKGENx 寄存器与相关参数（2026-12-21，含 ser1 实测）

这份记录把 CLKGEN 家族在 M7642 上能确定下来的东西集中起来。区分三类：

- **实证**：板子上读/写得到（`ser1` 的 `/dev/mem`），或 vendor 代码/寄存器流水；
- **同族 datasheet 证据**：MST786（MStar 11 年 TV SoC）datasheet 的 CLKGEN0/1 寄存器描述，
  与 M7642 的寄存器布局/字段语义一致，但 **source 数值表不同**，不能照抄它的 source 名称/速率；
- **推断/未知**：明确标出。

## 1. 三个 CLKGEN 块

MStar RIU 的“绝对地址”到物理地址：`phys = mstar_pm_base + (abs << 1)`，
`mstar_pm_base = 0x1f000000`；bank 内一个“寄存器 index”是 4 字节步进。

| 块 | RIU bank | 物理基址 | 大小 | 依据 |
|---|---|---|---|---|
| **CLKGEN2** | `0x100A` | `0x1f201400` | `0x200` | M7642 vendor `eMMC_linux.h:91-93`：`REG_BANK_CLKGEN2 0x500`。读 CLKGEN2 到 index 0x7f 都有非零值，0x1f201600 开始就是 CLKGEN0 |
| **CLKGEN0** | `0x100B` | `0x1f201600` | `0x200` | M7642 vendor `eMMC_linux.h:96-99`：`REG_BANK_CLKGEN0 0x580`；MST786 datasheet CLKGEN0 bank 100B，绝对地址到 `100BFB`，即末字节到物理 `0x1f2017f6` |
| **CLKGEN1** | `0x1033` | `0x1f206600` | `0x200` | MST786 datasheet：“CLKGEN1 Register (Bank = 1033)”；M7642 vendor `mhal_iic_reg.h:86`：`CLKGEN1_REG_BASE 0x103300`；`0x103300<<1 + 0x1f000000 = 0x1f206600`。`ser1` 读该段有大量 0x0101 形式的 clock 寄存器 |

- `0x1f201000` 不是 CLKGENx：它也不是这三个 bank 之一；此前 `notes/usb-port.md`
  把它叫 “clkgen 0x1f201000” 没有地址依据（该页内容也不具备 clock 寄存器那种
  0x0101 形式）。这次没有判定它属于哪个 IP，不要把它算进 CLKGEN。
- CLKGEN2 没有在 MST786 datasheet 里出现；M7642 的回读和 vendor eMMC 代码确认它存在。
- CLKGEN1 不在 eMMC 路径上。MST786 datasheet 里它是 ATSC/DVB/TS/音频等时钟；
  M7642 的 vendor IIC 头也把 IIC 时钟挂在 CLKGEN1。这次没有继续解它的全部 per-clock 寄存器。

## 2. CLKGEN0 每个 clock 寄存器的位布局

MST786 datasheet 的 `CKG_NFIE` 寄存器（CLKGEN0 index 0x64，绝对地址 `100BC8h`）：

| 位 | 字段 | 语义 |
|---|---|---|
| 0 | — | **Disable clock**：1 = 关 |
| 1 | — | **Invert clock** |
| 5:2 | — | **Select clock source**（4 bit） |
| 6 | — | **Glitch free enable** |
| 7 | — | Reserved |

M7642 vendor 头文件把同一个寄存器（`reg_ckg_fcie`，index 0x64）的 bit 6 命名为
`BIT_FCIE_CLK_SRC_SEL`、把 bits5:2 叫 `BIT_CLKGEN_FCIE_MASK`。

MStar mboot 源码补充了 bit6 的真实语义（是“glitch-free/最终 source select”，
不只是单纯的 enable）：

- `rastack/web/mboot/MstarCore/src/drivers/mmc/inc/config/eMMC_miami_uboot.h:154`
  的注释：`0: clk_xtal 12M, 1: clk_nfie_p1`；
- 同一来源的 `drvNAND_agate_uboot.h:364-365` 明确把 bit6 命名为
  `NFIE_CLK_GLITCH_FREE_EN`；`drvNAND_miami_uboot.h:652` 则叫
  `BIT_CLK_ENABLE = BIT6`；
- M7642 vendor `eMMC_platform.c` 的 `CONFIG_MSTAR_CLKM` 路径把时钟分成两级：
  `g_clk_nfie_p`（由 bits5:2 选择源）和 `g_clk_nfie`（其 parent 是
  `g_nfie_clk_xtal` 或 `g_nfie_clk_p`），见 `g_clk_nfie_p` /
  `g_clk_nfie` 的 handle 和连续的 `set_clk_source()` 调用；
- 关闭 CLKM 时，vendor 直接写寄存器的顺序是：清 bit6 → 读回并等 7 µs →
  改 bits5:2 → 再置 bit6。

因此正常运行时 bit6=1、输出由 bits5:2 选中的源；bit6=0 时最终输出退回 12 MHz
xtal。bit6 是 glitch-free 切换/最终源使能，**不是 gate**（gate 是 bit0）。
当前 CLKGEN0 driver 的 `M7642_CKG_FCIE_GFSW` 和“清 bit6 → 改源 → 置 bit6”序列
与这组证据一致；driver 的 `get_parent()` 在 bit6=0 时可能应返回 xtal（代码层面
待更新），normal case bit6 始终为 1。

**实测（ser1，2026-12-21）**：

- `0x1f201790`（CLKGEN0 index 0x64）初始 = `0x000000F0`：
  bit7=1、bit6=1、bits5:2=`0xC`、bit1=0、bit0=0 —— source=PLL 2x、gate 通、glitch-free 开。
- 写 bit7=0 → 读回 `0x70`；写 bit6=0 → 读回 `0xB0`；写 bit0=1 → 读回 `0xF1`；
  写 bit1=1 → 读回 `0xF2`。**这四个位都是可写 R/W**，测完均恢复 `0xF0`，系统 uptime 正常。
- bits5:2 的 16 个值逐个写/读回：`0x00C0..0x00FC` 全部按值保留；测完恢复 `0xF0`。
- CLKGEN2 `reg_ckg_fcie_syn`（`0x1f201430`，index 0x0C）初始 `0x00000001`：
  写 0/1/2/3 读回同值；写 4/8 读回 0 —— **只有 bits1:0 是 R/W 字段**，不是 4-bit 或更多；
  测完恢复 `0x00000001`。vendor 要求该字段必须为 `01`。
- 与 Android 状态对照：Android 工作态和 ser1 启动态 `reg_ckg_fcie` 都是 `0x00F0`，
  `reg_ckg_fcie_syn` 都是 `0x00000001`。
- 这些写测试只动了没有 storage driver 的 ser1 上的 CLKGEN 寄存器；没有做任何分区写。

外部 MStar TV 日志也能交叉印证字段：

- 300 kHz 状态：`reg_ckg_fcie = 0x0074`（bit0=0、bits5:2=0xD、bit6=1、bit7=0）；
- 50 MHz 状态：`0x006C` / `0x00EC`（bit0=0、bits5:2=0xB、bit6=1、bit7 可为 0/1）。

所以 bit7 不是工作必需位；driver 保持它不动是安全的，但它的真实用途仍未证实。

## 3. M7642 eMMC clock 的 source 表（index 0x64, bits5:2）

速率为 M7642 vendor `eMMC_platform.c` 的 `eMMC_clock_setting()` switch 值
（`BIT_FCIE_CLK_*`，`eMMC_linux.h:201-216`）；非 clock_gen 的 `0xA/B/C` 见下：

| 值 | 名称 / 速率 | 说明 |
|---|---|---|
| `0x0` | 12 MHz / `g_nfie_clk_xtal` | 晶体 |
| `0x1` | 20 MHz | clock_gen |
| `0x2` | 32 MHz | clock_gen |
| `0x3` | 36 MHz | clock_gen |
| `0x4` | 40 MHz | clock_gen |
| `0x5` | 43.2 MHz | clock_gen |
| `0x6` | 54 MHz | clock_gen |
| `0x7` | 62 MHz | clock_gen |
| `0x8` | 72 MHz | clock_gen |
| `0x9` | 86 MHz | clock_gen |
| `0xA` | `g_nfie_clk_emmcpll`（vendor `gu8clkeMMCtable[10]`） | **当前代 MStar eMMC source map 中未使用/默认保留**；旧代 Napoli/Einstein 才把它定义为 `BIT_FCIE_CLK_EMMC_PLL`。M7642 eMMC driver 从不选它 |
| `0xB` | eMMC PLL 1x | `BIT_FCIE_CLK_EMMC_PLL_1X` |
| `0xC` | eMMC PLL 2x | `BIT_FCIE_CLK_EMMC_PLL_2X` |
| `0xD` | 300 kHz | clock_gen；另需 `reg_emmcpll_0x1d` bit0 |
| `0xE` | 24 MHz | clock_gen (`g_nfie_clk_xtal_24`) |
| `0xF` | 48 MHz | clock_gen |

对 `0xA` 的结论（MStar mboot 源码证据）：

- 与 M7642 source 表相同的一代 MStar header（`eMMC_miami_uboot.h`、
  `eMMC_monaco_uboot.h`、`eMMC_clippers_uboot.h`、`eMMC_celtics_uboot.h`、
  `eMMC_muji_uboot.h`）都把 `0xA` 注释掉、不定义名字；同代 NAND 的
  `drvNAND_miami_uboot.h` 也直接从 `0x9` 跳到 `0xB` 的 `1X_P`。
- 只有更老的 Napoli/Einstein (`eMMC_napoli_uboot.h:245`,
  `eMMC_einstein_uboot.h:232`) 才把 `0xA` 定义成 `BIT_FCIE_CLK_EMMC_PLL`；
  在那一代 PLL 路径确实选择 `0xA`。到 M7642 这一代，PLL 输出拆成了 `0xB` 1X /
  `0xC` 2X，eMMC driver 只选 B/C。
- M7642 vendor driver 的 `eMMC_clock_setting()` 只处理 `0x0..0x9,0xB..0xF`；
  `0xA` 不在 switch 中，`u16_ClkParam` 若等于 0xA 会走 `default` 报错。
  `gu8clkeMMCtable[10] = "g_nfie_clk_emmcpll"` 是 clock manager 的 legacy 名字，
  不是 eMMC 驱动会请求的 mux input。
- 因此 **对 M7642 eMMC 的 DTS/clock driver，0xA 不需要建模**；它的物理速率仍可
  通过硬件测量得到，但不影响当前 DTS 参数。它是否在别的 clock consumer 上使用，
  没有证据。

CLKGEN0 driver 登记 `xtal`、`emmc_pll_1x`、`emmc_pll_2x` 三个 parent；bootloader
若选了未建模的 clock_gen 值，`get_parent()` 会 warn 并退回 crystal。

## 4. CLKGEN2 / FCIE sync 字段

- 地址 `0x1f201430` = CLKGEN2 index 0x0C，vendor 名 `reg_ckg_fcie_syn`。
- 实测 bits1:0 R/W，bits2+ 写不进去；当前/vendor 要求值 `0x01`。
- 语义未完全解，但已可排除“它是 CLKGEN0 那种门控寄存器”：
  - vendor 只做 `(v & 3) != 1` 的检查，然后清 bits1:0 再置 bit0；
  - 若按 CLKGEN0 的 bit0=disable 解释，`01` 反而是关，明显不成立。
  - MST786 同族 datasheet 的 CLKGEN1 有一批 `CKG_*_SYN` 寄存器，例如
    `CKG_FUART0_SYN[3:0]`：**bits1:0 是四选一 clock source select**
    （`01` = MEMPLL_CLK，默认也是 `0x01`），没有 gate/invert。
  - 因此 `reg_ckg_fcie_syn` **可能**是 **2-bit 四选一 source mux**，`01` 选某个
    PLL/固定源；它不是 gate，也不是 divider。若照 `CKG_FUART0_SYN` 的映射，
    `01` 可能是 `MEMPLL_CLK`（但 M7642 的 MEMPLL 名字/速率也没有证据）。
    但 M7642 vendor 代码没有为它调用
    `get_handle`/`set_clk_source`，只把它当作 must-be-01 的静态 strap；MST786
    只是同族类比，不能证明 M7642 的四个 parent 名称/速率。
  - 目前没有 M7642 CLKGEN2 文档或消费者实验能给出 parent 表；不能在 DTS 中
    编造 CLKGEN2 mux/parent。等 datasheet 或 eMMC host 消费者实验再定。
- 目前 `clkgen0` 驱动不碰 CLKGEN2；eMMC host 节点将来需要同时处理 `FCIE` 和
  `FCIE_SYN` 两个时钟源（SigmaStar 新 SoC 的 DTS 也是 `clk_fcie` + `clk_fcie_syn`）。

## 5. PLL “200 MHz” 行的实际频率：约 191.92 MHz

MStar MST6M16GS datasheet（`rastack/web/mstar_ds.txt:2273`）给出同一家族的
DDFSET 合成器公式：

```
DDR_FREQ = (MPLL_FREQ * 128 * LOOP_DIV1 * LOOP_DIV2)
           / (DDFSET * IN_DIV1 * IN_DIV2)
```

把 eMMC PLL 的 24-bit DDFSET 按 `DDFSET_eff = raw / 8192` 代入，取 MPLL_FREQ =
432 MHz、pdiv=1/2/4/7 对应除数 1/2/4/8，代入 vendor 表：

- 15 个非 200M 行都精确得到标称值，例如 `0x2B3333`/pdiv1 → 160.000011 MHz、
  `0x399999`/pdiv1 → 120.000019 MHz、`0x360000`/pdiv4 → 32.000000 MHz；
- 200M 行的 `0x2403D8`/pdiv1 → **191.919955 MHz**；
- vendor 注释掉的备选值 `0x228F5C`/pdiv1 → **200.000014 MHz**。
- ser1 的 PLL dump（`m7642-build/logs/emmcpll-ser1-0x1f247e00.hex`）在
  0x60/0x64 读出 `0x03d8`/`0x24`、pdiv=1，说明板子当前就是上述 191.92MHz 行。

因此：

- 当前被 vendor 称为 `eMMC_PLL_CLK_200M` 的活动设置，真实输出是 **约
  191.92 MHz（可视为 192 MHz 档）**，不是 200 MHz，也不是 195 MHz；
- vendor 源码里的 `// 195MHz`（`eMMC_platform.c:6100`）和
  `eMMC_ip_verify.c:1581` 的 `195/4=48.75` 是**不准确的注释/近似标签**；
- 备选的 `0x22/0x8F5C` 才是 200 MHz 设置，但 M7642 vendor 代码没有使用它；
- 这是基于公式和 16 行表的高置信静态推导；仍未用频率计直接测量。
- **v2 PLL driver 已按 192000000 报告该行**（之前一度按 vendor 注释报 195，已纠正）；
  consumer 应请求 192 MHz（或使用 192 MHz `max-frequency`），不能请求 nominal 200 MHz。

## 6. 还没确定的

1. `0xA`（`g_nfie_clk_emmcpll`）：已确认当前代 eMMC source map 未使用；旧代
   Napoli/Einstein 才把它当 `BIT_FCIE_CLK_EMMC_PLL`，M7642 不选它。物理速率不影响
   当前 eMMC DTS（若别处有 consumer 另算）；
2. bit7 的真实用途（MST786 写 Reserved；M7642 上 R/W，默认 1，外部日志可为 0）；
3. CLKGEN2 `reg_ckg_fcie_syn` 的四个 parent 名称/速率（bits1:0 已验证必须 `01`；仅从 MST786 同族字段推测可能为 source select，M7642 vendor 只当静态 strap）；
4. CLKGEN1 的 M7642 per-clock 寄存器表（本机不需要给 eMMC 用）；
5. PLL 200M 行的**精确**实际频率：DDFSET 公式给出 191.919955 MHz（约 192 MHz），仍需硬件测量确认；
6. clock_gen 其余 source 的 parent PLL/clock provider（12M/20M/... 的来源）。
7. vendor Android 的 `/sys/kernel/debug/clk/clk_summary` 只有表头（没有注册任何 CCF clock），
   `mik.ko`/`misck.ko`/`kdrv_platform.ko` 里也没有 `nfie_clk`/`clkgen` 字样；
   厂商的 CLKM 不在可见的 Linux 模块里，无法从 Android 反查这些源的名字/频率。

## 参考

- MST786 datasheet：`~/coding/mst786.pdf` / `~/coding/mst786.txt`，
  CLKGEN0 bank 100B index 0x64（PDF p.173-174 附近），CLKGEN1 bank 1033（p.1068 起）。
- MST6M16GS datasheet：`rastack/web/mstar_ds.txt:2273`，DDFSET 合成器公式
  `DDR_FREQ = (MPLL_FREQ*128*LOOP_DIV1*LOOP_DIV2)/(DDFSET*IN_DIV1*IN_DIV2)`。
- M7642 vendor：
  `m7642-build/kernel/linux-git/drivers/mmc/host/mstar-mci/eMMC_linux.h`（bank/source 定义）、
  `eMMC_platform.c`（source 切换、`gu8clkeMMCtable`、PLL table）。
- ser1 实测日志：
  `m7642-build/logs/clkgen-ser1-0x1f201000-0x1f201a00.hex`、
  `m7642-build/logs/pll-ddfset-check-20261221.txt`（16 行 DDFSET 公式核对）、
  `clkgen-ser1-sweep-20261221.txt`、`clkgen-ser1-bit-tests-20261221.txt`、
  `emmcpll-ser1-0x1f247e00.hex`。
- 外部 MStar TV 日志：RT809 L49M2-AA（`reg_ckg_fcie 0x574` / 300K）、
  DEXP U43D9100H 与康佳 D34A（`0x6C`/`0xEC` / 50MHz），见 web 检索记录。
- MStar legacy mboot 源码（source 表与 M7642 同代，平台名 Miami/Monaco/Clippers/
  Celtics/Muji；不是 M7642 的完整 bootloader）：
  `rastack/web/mboot/MstarCore/src/drivers/mmc/inc/config/eMMC_miami_uboot.h`、
  `.../src/config/eMMC_platform.c`、`.../src/common/eMMC_ip_verify.c`、
  `.../drivers/unfd/inc/config/drvNAND_miami_uboot.h`、
  `.../drvNAND_agate_uboot.h`、`.../src/config/drvNAND_platform.c`。
  其中 `eMMC_miami_uboot.h` 的 source map 值（含 0xB/0xC 1X/2X、0xD 300K、
  0xE 24M、0xF 48M、0xA 留空）与 M7642 vendor kernel 的 map 相同。

## 7. 当前能写进 DTS 的参数（2026-12-21）

### CLKGEN0（eMMC clock，已进 draft）

```dts
clkgen0: clock-controller@1f201600 {
        compatible = "mstar,m7642-clkgen0";
        reg = <0x0 0x1f201600 0x0 0x200>;
        clocks = <&xtal>, <&emmc_pll MSTAR_M7642_EMMC_PLL_1X>,
                 <&emmc_pll MSTAR_M7642_EMMC_PLL_2X>;
        clock-names = "xtal", "emmc_pll_1x", "emmc_pll_2x";
        #clock-cells = <1>;
};
```

已确定的 DTS 参数：base/size/compatible、3 个已有 provider 的 parent、
`#clock-cells = <1>`、输出 ID `MSTAR_M7642_CLKGEN0_FCIE`。

还不能写进 DTS 的 mux input 是其余 clock_gen source 的 parent provider
（`0xA` 不属于当前 eMMC source map，不是需要的 DTS input）。因此现在 `clocks`
只有 3 项；bootloader 若选了未建模的 clock_gen 源，`get_parent()` 会 fallback。

### CLKGEN2

已确定：base `0x1f201400`、size `0x200`、index `0x0C`（`0x1f201430`）
是一个只有 bits1:0 可写的 `reg_ckg_fcie_syn` 字段，当前必须 `01`。M7642 vendor
代码只把它当作静态 strap（没有 clock manager handle），MST786 的
`CKG_*_SYN` 布局只是同族类比，不能证明四个 parent 名称/速率；因此暂不加
CLKGEN2 DTS 节点；eMMC host 未来可以把它当独立 `FCIE_SYN` clock 或由 host
驱动配置 strap，直到有 CLKGEN2 资料/provider。

### CLKGEN1

已确定：base `0x1f206600`、size `0x200`；不在 eMMC 路径上，per-clock 表未解；
暂不加 DTS 节点。

### 还没有的（也是“all DTS parameters”的剩余部分）

- clock_gen sources 的 provider/父时钟；
- CLKGEN2 `FCIE_SYN` 的四个 parent 名称/速率；
- CLKGEN1 的 per-clock 表和消费者；
- PLL “200M” 行的精确频率：DDFSET 公式给出 191.919955 MHz（约 192 MHz），仍需硬件测量确认。
- `0xA` 不是剩余项：当前代 eMMC driver 不选它，只有旧代 Napoli/Einstein 用
  `0xA = BIT_FCIE_CLK_EMMC_PLL`；它的物理速率只影响 hypothetical 的其他 consumer。
