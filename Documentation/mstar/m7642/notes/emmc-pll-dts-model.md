# eMMC PLL 的 DT 模型（2026-12-21）

> 目的：在写 clk v2 binding/driver 之前，先把 eMMC PLL 在设备树里怎么表示定下来。
> 对应上游 TODO：`CURRENT.md`「eMMC PLL v2 需要先定 clock 模型（syscon / CLKGEN0 clock-controller / two clocks）」。

## 结论

**选 CLKGEN0 clock-controller + 独立的 PLL provider。**

- `mstar,m7642-emmc-pll` 只描述 PLL 自己那一段（`0x1f247e00`，0x100 字节），
  `clocks = <&xtal>`，`#clock-cells = <1>`（1x/2x），**不再引用 CLKGEN0**；
- CLKGEN0 里给 eMMC 用的 source mux + gate 是**另一个 clock**，归 M7642 的
  CLKGEN0 clock controller（节点/驱动以后单独加），eMMC host 的 `clocks` 指向
  那个最终时钟；
- 这样 Conor 的两条意见都成立：第二个 reg 不再从别人的时钟块里 carve 4 字节；
  PLL 和 gate 确实是两个 clock（两个 provider）。

这同时回答了 12-10 v1 线程里 Conor 的评论：
<https://lore.kernel.org/all/20261210082710.7-1-emfox@debian.org/>

**DTS 草稿**：`patches/emmc-clock-dts/` 两封，基于 `upstream-dts-v3`（`c619556`），
分支 `emmc-clk-dts-wip`（`f44f859b9d68`）。第一封加 PLL 节点（`#clock-cells = <1>`，1x/2x），
第二封加 CLKGEN0 节点（`#clock-cells = <1>`，输出 `FCIE`）。

```dts
	emmc_pll: clock-controller@1f247e00 {
		compatible = "mstar,m7642-emmc-pll";
		reg = <0x0 0x1f247e00 0x0 0x100>;
		clocks = <&xtal>;
		#clock-cells = <1>;
	};
```

CLKGEN0 节点（第二封草稿，driver 已写）：

```dts
	clkgen0: clock-controller@1f201600 {
		compatible = "mstar,m7642-clkgen0";
		reg = <0x0 0x1f201600 0x0 0x200>;
		clocks = <&xtal>, <&emmc_pll MSTAR_M7642_EMMC_PLL_1X>,
			 <&emmc_pll MSTAR_M7642_EMMC_PLL_2X>;
		clock-names = "xtal", "emmc_pll_1x", "emmc_pll_2x";
		#clock-cells = <1>;
	};

	mmc@1f222600 {
		clocks = <&clkgen0 MSTAR_M7642_CLKGEN0_FCIE>;
	};
```

## CLKGEN0 v1（2026-12-21 已写，见 `patches/upstream-clkgen0-v1/`）

- 一个 `clock-controller@1f201600` 节点，不是每个 mux 一个节点；`#clock-cells = <1>`，
  目前只有一个输出 `MSTAR_M7642_CLKGEN0_FCIE`。
- 该输出 = CLKGEN0 index 0x64 的 16 选 1 源 mux（bits5:2）+ 同一寄存器 bit0 的 gate
  （1 = 关）。driver 用 custom mux ops 镜像 vendor 的切换序列（清 bit6、等 7 µs、
  改 bits5:2、再置 bit6），bit7 原样保留。
- 目前只登记了 3 个 parent：`xtal`（源值 0x0）、`emmc_pll_1x`（0xB）、`emmc_pll_2x`
  （0xC）。bootloader 若选了别的源，`get_parent()` 会 warn 并退回 crystal。
- clock_gen 的其余源和 300 kHz 识别档还没建模（见下面第 4 条）；serial/SD 识别路径
  因此还没完整。

## 寄存器证据（为什么 v1 的模型不对）

`reg_ckg_fcie` = CLKGEN0 index 0x64 = **0x1f201790**（vendor `eMMC_linux.h:102`）：

| 位 | vendor 名 | 实际语义 |
|---|---|---|
| 0 | `BIT_FCIE_CLK_GATING` | **gate，1 = 关**；vendor 只清不置 |
| 1 | `BIT_FCIE_CLK_INVERSE` | 反相 |
| 5:2 | `BIT_CLKGEN_FCIE_MASK` | **4 bit 源选择**：`0xB` = PLL 1x，`0xC` = PLL 2x，`0xD` = 300 kHz，其余是 clock_gen 档；`0xA` 在当前代 MStar eMMC source map 中保留/未使用（旧代 Napoli/Einstein 才定义为 `BIT_FCIE_CLK_EMMC_PLL`） |
| 6 | `BIT_FCIE_CLK_SRC_SEL` | **glitch-free/最终 source select**：vendor 在 PLL 和 clock_gen 两条路径都先清后置；MStar 时钟管理器的 `g_clk_nfie` 父 mux 显示 0=12MHz xtal、1=`g_nfie_clk_p`，所以不是 gate |
| 7 | — | 厂方正常态 `0x00f0` 里是 1，vendor 代码不动它 |

厂方正常态 `0x00F0`（`notes/confirmed-facts.md` §34.46）：
bit0 = 0（gate 通）、mask = `0xC`（PLL 2x）、bit6 = 1、bit7 = 1。

- 上游 v1 driver 把 **bit6 当 gate**（enable 时置 1）——错的；真正的 gate 是 bit0，
  而且极性是 1 = 关。本地 `serial-console-20261220` 的
  `drivers/clk/mstar/clk-m7642-emmc-pll.c` 已经改成 bit0/bit1/mask/bit6 的语义，
  但**上游 v1 patch 还是旧版**。
- `CURRENT-NEXT-STEPS.md` 里「bit6 = 源选择（1 = PLL）」的说法也只说对了一半：
  bit6 在 clock_gen 路径同样会置 1。真正的 16 选 1 在 bits5:2。

PLL 自己那段（`eMMC_platform.c`，寄存器号是 16-bit index，字节偏移要 `<< 2`）：

| 项 | index | 字节偏移 | 说明 |
|---|---|---|---|
| `reg_emmcpll_fbdiv` | 0x04 | 0x10 | 写 `6` |
| `reg_emmcpll_pdiv` | 0x05 | 0x14 | PostDIV |
| `reg_emmc_pll_reset` | 0x06 | 0x18 | bit0 |
| `reg_emmc_pll_test` | 0x07 | 0x1c | 只有 20 MHz 档置 bit10 |
| `reg_ddfset_15_00` | 0x18 | 0x60 | |
| `reg_ddfset_23_16` | 0x19 | 0x64 | |
| `reg_emmcpll_0x1d` | 0x1d | 0x74 | 300 kHz 相关 bit0 |

PLL 输出（2026-12-21 核实）：

- PDIV 的值 1/2/4/7 对应注释里的 PostDIV 2/4/8/16。表里的频率是 **1x** 输出；
  硬件还有 **2x** 输出，eMMC 的 clock mux 用 `0xB`/`0xC` 选 1x/2x。
- 这次 v2 把 1x/2x 都注册为 PLL 的输出（`#clock-cells = <1>`）：1x 是表驱动的
  主时钟，2x 是它的固定 2 倍。
- `CLK_SRC_EMMC_PLL_4X_CLK` 这个宏在 vendor 里**没有被使用**；`reg_emmcpll_0x1c`
  的 bit8/bit9 注释为 "meta issue of clk4x and skew"，属于 pad/PHY 的
  HS200/HS400 设置（SDR/DDR 置 bit9，HS200/HS400 置 bit8），不是 clock mux 的源选择。
- **0xA 不是 eMMC 的 4x 证据**：同代 MStar mboot source 的 eMMC/NAND source map
  （miami/monaco/clippers/celtics/muji）都把 0xA 留空/不定义，PLL 路径只用
  0xB/0xC；旧代 Napoli/Einstein 才用 0xA=BIT_FCIE_CLK_EMMC_PLL。M7642 vendor
  的 `gu8clkeMMCtable[10]="g_nfie_clk_emmcpll"` 只是 clock manager 的 legacy
  名字，eMMC driver 从不请求它。v2 只暴露 1x/2x 是合理的；4x 是否存在/如何选
  仍是单独问题。

另：PLL 16 行表里除 200M 行外，`rate * DDFSET` 都精确落在 6912/2^k（pdiv 1/2/4/7）；
200M 行按 MStar DDFSET 公式（`mstar_ds.txt:2273`）代入为 **191.919955MHz**；
`0x22/0x8f5c` 备选值才是 200MHz。vendor 注释里的 195MHz（`eMMC_ip_verify.c:1581`）
不准确；v2 driver 已按 192MHz 报告，精确值仍建议硬件测量；详见
[clkgen-registers.md](clkgen-registers.md) §5。

## 为什么不是 syscon

- Conor 的原话是「gate 那 4 字节应该是对别的 syscon 的引用」。如果做成
  syscon，PLL 驱动就要去 poke **别的块**的寄存器，而且 CLKGEN0 那个字里
  除了 gate 还有 4-bit 源选择；syscon 只会让 PLL 驱动继续兼职时钟树。
- CLKGEN0 自己就是一个 clock controller（Daniel 的 WIP 树就是这么分的：
  `clkgen` 节点 + gate/mux provider，见
  <https://github.com/fifteenhex/linux/tree/intern-miyoo-master/arch/arm/boot/dts/sigmastar>）。
  这样 PLL 节点不用引用 CLKGEN0，4 字节 carve 的问题自然消失。

## 对 clk v2 的影响（2026-12-21 已按此写出，见 `patches/upstream-clk-v2/`）

binding：

- 删掉第二个 `reg`、`reg-names`、gate 的描述；只保留 PLL 自己的一个 range；
- `#clock-cells` 为 `<1>`（1x、2x 两个输出），加 `include/dt-bindings/clock/mstar-m7642-emmc-pll.h`；`clocks` 只留一个 parent，去掉不需要的 `clock-names`；
- `examples` 删掉 Conor 说的「provider 节点」（工具会 falsify 一个）；
  节点名用通用的 `clock-controller@...`，不要 `emmc-pll@...`；
- PLL 块没有独立的 power/enable 位：vendor 的 `eMMC_pll_setting()` 只做 reset
  和表编程，没有 power 位；eMMC 路径上的 enable 是 CLKGEN0 的 gate（归
  CLKGEN0 clock controller）。`reg_emmcpll_0x68` bit0 的 `reg_emmc_en` 和 bit1
  `reg_emmc_ddr_en` 是 pad/PHY 设置，不是 PLL clock gate。
- CLKGEN0 的 binding 已在 `patches/upstream-clkgen0-v1/` 单独做，不塞进本 binding。

driver：

- 删掉 `gate` 的 `ioremap`、`enable`/`disable`/`is_enabled`、`M7642_CKG_EMMC_PLL`；
- 保留 `CLK_SET_RATE_GATE`（PLL 在用时不能重编程）；
- 其余 Sashiko 项照 `patches/upstream-clk/README.md` 修。

## 还没定 / 要实机确认

1. **bit6 / bit7**：bit6 是 glitch-free/最终 source select（MStar mboot 的
   `NFIE_CLK_GLITCH_FREE_EN`/`BIT_CLK_ENABLE`；0=12MHz xtal，1=`g_nfie_clk_p`），
   bit7 实测 R/W（默认 1，外部日志也见 0），仍属保留位。CLKGEN0 driver 按 vendor
   序列操作 bit6、保持 bit7 不动。详见 [clkgen-registers.md](clkgen-registers.md)。
2. ~~PLL 是否有独立的 power/enable 位~~（2026-12-21 核实）：**没有**。vendor 的
   `eMMC_pll_setting()` 只写 reset/DDFSET/fbdiv/pdiv/test；gate 在 CLKGEN0。
   `reg_emmcpll_0x68` bit0/1 的 `reg_emmc_en`/`reg_emmc_ddr_en` 是 pad/PHY 的
   上电/模式设置（`eMMC_pads_switch()` 写），不属于 PLL clock provider。
3. **CLKGEN2** 的 `reg_ckg_fcie_syn`（0x1f201430，bit0/1 必须 `01`）属于哪个
   clock；它不是 PLL，也不在 CLKGEN0 的 0x64 字里。
4. **clock_gen 的源**：vendor `eMMC_clock_setting()` 给出 12M/20M/32M/36M/40M/43.2M/
   54M/62M/72M/86M/300k/24M/48M 的速率（见 [clkgen-registers.md](clkgen-registers.md)），
   但这些源自身的 parent/PLL provider 还不在树里；`0xA` 属于旧代名称、当前 eMMC driver 不选它。
   PLL 最低只有 20 MHz，eMMC 识别要 400 kHz 级别的时钟，所以 CLKGEN0 的完整模型
   还需要这些源。
5. ~~CLKGEN0 是一个 clock-controller 节点还是每个 mux 一个节点~~（2026-12-21 定）：
   一个 `mstar,m7642-clkgen0` clock-controller 节点，输出用 clock ID。

## 参考

- vendor：`m7642-build/kernel/linux-git/drivers/mmc/host/mstar-mci/eMMC_linux.h`、
  `eMMC_platform.c`（`eMMC_clock_setting()` / `eMMC_pll_setting()`）
- 本地已修正的驱动：`kernel/linux-full` 分支 `serial-console-20261220`，
  `drivers/clk/mstar/clk-m7642-emmc-pll.c`
- Daniel 的 WIP：<https://github.com/fifteenhex/linux/tree/intern-miyoo-master/arch/arm/boot/dts/sigmastar>
- 文档：`notes/confirmed-facts.md` §34.46（CLKGEN0 位解码）、
  `CURRENT-NEXT-STEPS.md`「四·补.2 / 四·补.3」
