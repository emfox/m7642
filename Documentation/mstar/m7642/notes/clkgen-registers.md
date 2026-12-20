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
`BIT_FCIE_CLK_SRC_SEL`、把 bits5:2 叫 `BIT_CLKGEN_FCIE_MASK`；结合 MST786 的描述和
vendor 切换代码，**bit6 实际是 glitch-free enable**（source 切换前清、切换后再置），
不是 gate。CLKGEN0 driver 的 `M7642_CKG_FCIE_GFSW` 就是按这个证据命名的。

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
| `0xA` | **`g_nfie_clk_emmcpll`**（vendor `gu8clkeMMCtable[10]`） | **速率/作用未证实**；header 没有 `BIT_` 名。可能是 PLL base/4x，见下。注意 MST786 同位置是 80MHz，不能套用 |
| `0xB` | eMMC PLL 1x | `BIT_FCIE_CLK_EMMC_PLL_1X` |
| `0xC` | eMMC PLL 2x | `BIT_FCIE_CLK_EMMC_PLL_2X` |
| `0xD` | 300 kHz | clock_gen；另需 `reg_emmcpll_0x1d` bit0 |
| `0xE` | 24 MHz | clock_gen (`g_nfie_clk_xtal_24`) |
| `0xF` | 48 MHz | clock_gen |

对 `0xA` 的当前结论：它是 vendor clock manager 的一个真实名字（不是“空”），
但 M7642 的 header/驱动没有给出它的速率，也没有任何代码选择它；
`CLK_SRC_EMMC_PLL_4X_CLK` 宏存在但未使用。它是否就是 4x/PLL base，**仍不确定**。
因此 CLKGEN0 driver 只登记 `xtal`、`emmc_pll_1x`、`emmc_pll_2x` 三个 parent；
bootloader 若选了 `0xA` 或其他未建模值，`get_parent()` 会 warn 并退回 crystal。

## 4. CLKGEN2 / FCIE sync 字段

- 地址 `0x1f201430` = CLKGEN2 index 0x0C，vendor 名 `reg_ckg_fcie_syn`。
- 实测 bits1:0 R/W，bits2+ 写不进去；当前/vendor 要求值 `0x01`。
- 语义未完全解，但已可排除“它是 CLKGEN0 那种门控寄存器”：
  - vendor 只做 `(v & 3) != 1` 的检查，然后清 bits1:0 再置 bit0；
  - 若按 CLKGEN0 的 bit0=disable 解释，`01` 反而是关，明显不成立。
  - MST786 同族 datasheet 的 CLKGEN1 有一批 `CKG_*_SYN` 寄存器，例如
    `CKG_FUART0_SYN[3:0]`：**bits1:0 是四选一 clock source select**
    （`01` = MEMPLL_CLK，默认也是 `0x01`），没有 gate/invert。
  - 因此 `reg_ckg_fcie_syn` 很可能是 **2-bit 四选一 source mux**，`01` 选某个
    PLL/固定源；它不是 gate，也不是 divider。M7642 的四个 parent 名称/速率仍无资料。
  - 等 CLKGEN2 的 datasheet 或 eMMC host 消费者实验再定 parent 表；在此之前
    不能把它当 CLKGEN0 的 clock-gate 字段。
- 目前 `clkgen0` 驱动不碰 CLKGEN2；eMMC host 节点将来需要同时处理 `FCIE` 和
  `FCIE_SYN` 两个时钟源（SigmaStar 新 SoC 的 DTS 也是 `clk_fcie` + `clk_fcie_syn`）。

## 5. 附带发现：PLL 的 “200 MHz” 行可能实际是 ~192 MHz

用 vendor `eMMC_pll_setting()` 的 16 行表做算术检查：对除 200M 外的 15 行都有

```
rate_nominal * (hi + lo/65536) = 6912 / 2^k    (k = 0,1,2,3 for pdiv=1,2,4,7)
```

（pdiv=1→6912，pdiv=2→3456，pdiv=4→1728，pdiv=7→864；15 行都精确到浮点误差）。
但 200M 行（`0x24/0x03d8`，pdiv=1）乘出来是 `7203`，按同一关系得到 **~191.9 MHz**。
vendor 代码里注释掉的备选值 `0x22/0x8f5c` 反而正好给出 200.0 MHz，
当前值旁边 vendor 自己的注释写的是 “195MHz”。

⟹ 这是一个**静态推导/待实测**的发现：
- 如果 vendor 的 200M 行确实是 192 MHz 附近，我们 v2 PLL driver 把该行报成
  `200000000` 会偏约 4%；
- 但还没有硬件频率测量来钉死。需要在 ser1（或板端）用可靠的频率计数/示波器，
  或找到 M7642 PLL 公式文档后再决定是否改 table。
- 当前不要改 v2 driver，先记录；eMMC 52 MHz 及以下的表值是精确的。

## 6. 还没确定的

1. `0xA`（`g_nfie_clk_emmcpll`）的速率/它和 4x 的关系；
2. bit7 的真实用途（MST786 写 Reserved；M7642 上 R/W，默认 1，外部日志可为 0）；
3. CLKGEN2 `reg_ckg_fcie_syn` 的四个 parent 名称/速率（bits1:0 已判定为 source select，`01` 值已验证）；
4. CLKGEN1 的 M7642 per-clock 寄存器表（本机不需要给 eMMC 用）；
5. PLL 200M 行的实际输出频率；
6. clock_gen 其余 source 的 parent PLL/clock provider（12M/20M/... 的来源）。
7. vendor Android 的 `/sys/kernel/debug/clk/clk_summary` 只有表头（没有注册任何 CCF clock），
   `mik.ko`/`misck.ko`/`kdrv_platform.ko` 里也没有 `nfie_clk`/`clkgen` 字样；
   厂商的 CLKM 不在可见的 Linux 模块里，无法从 Android 反查这些源的名字/频率。

## 参考

- MST786 datasheet：`~/coding/mst786.pdf` / `~/coding/mst786.txt`，
  CLKGEN0 bank 100B index 0x64（PDF p.173-174 附近），CLKGEN1 bank 1033（p.1068 起）。
- M7642 vendor：
  `m7642-build/kernel/linux-git/drivers/mmc/host/mstar-mci/eMMC_linux.h`（bank/source 定义）、
  `eMMC_platform.c`（source 切换、`gu8clkeMMCtable`、PLL table）。
- ser1 实测日志：
  `m7642-build/logs/clkgen-ser1-0x1f201000-0x1f201a00.hex`、
  `clkgen-ser1-sweep-20261221.txt`、`clkgen-ser1-bit-tests-20261221.txt`、
  `emmcpll-ser1-0x1f247e00.hex`。
- 外部 MStar TV 日志：RT809 L49M2-AA（`reg_ckg_fcie 0x574` / 300K）、
  DEXP U43D9100H 与康佳 D34A（`0x6C`/`0xEC` / 50MHz），见 web 检索记录。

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

还不能写进 DTS 的 mux input：`0xA`（`g_nfie_clk_emmcpll`，速率未知）、
其余 clock_gen source 的 parent provider。因此现在 `clocks` 只有 3 项；
bootloader 若选未建模的源，`get_parent()` 会 fallback。

### CLKGEN2

已确定：base `0x1f201400`、size `0x200`、index `0x0C`（`0x1f201430`）
是一个只有 bits1:0 可写的 `reg_ckg_fcie_syn` 字段，当前必须 `01`。根据 MST786
同族 `CKG_*_SYN` 字段的布局，它应是 **2-bit 四选一 source select**（不是 gate），
但 M7642 的 4 个 parent 名称/速率还不知道；因此还不能为它写 `clocks` 列表，
暂不加 CLKGEN2 DTS 节点；eMMC host 未来需要把它当独立 `FCIE_SYN` clock（或
由 host 驱动配置 strap，直到 CLKGEN2 provider 出现）。

### CLKGEN1

已确定：base `0x1f206600`、size `0x200`；不在 eMMC 路径上，per-clock 表未解；
暂不加 DTS 节点。

### 还没有的（也是“all DTS parameters”的剩余部分）

- `0xA` 的速率（可能是 PLL base/4x）与 `0xA` 是否应该是一个 DTS clock input；
- clock_gen sources 的 provider/父时钟；
- CLKGEN2 `FCIE_SYN` 的语义及 parent；
- CLKGEN1 的 per-clock 表和消费者；
- PLL 200M 行的实际频率。
