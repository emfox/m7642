# CLKGENx DTS 参数结论

状态：2026-12-21。寄存器证据、实测和原始推导在
[clkgen-registers.md](clkgen-registers.md)。

## 结论

当前 eMMC 路径只需要 **CLKGEN0** 一个 DTS 节点；CLKGEN1 不在 eMMC 路径上，
CLKGEN2 的 `reg_ckg_fcie_syn` 还缺 parent 表，因此 CLKGEN1/2 暂时都不加 DTS 节点。
CLKGEN0 当前能写进 DTS 的全部参数如下（也就是 `patches/emmc-clock-dts/`
里正在使用的那组）：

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

| DTS 属性 | 值 | 依据 |
|---|---|---|
| `compatible` | `mstar,m7642-clkgen0` | binding/driver |
| `reg` | base `0x1f201600`, size `0x200` | M7642 vendor `eMMC_linux.h`；MST786 CLKGEN0 bank 100B 与实测 |
| `#clock-cells` | `<1>` | 一个输出 `MSTAR_M7642_CLKGEN0_FCIE` |
| `clocks` | `<&xtal>`, `<&emmc_pll 1X>`, `<&emmc_pll 2X>` | 当前有 clock provider 的 3 个 mux 输入（source `0x0/0xB/0xC`） |
| `clock-names` | `xtal`, `emmc_pll_1x`, `emmc_pll_2x` | driver 查找顺序 |

寄存器参数（不进 DTS，但决定 driver）：eMMC 时钟寄存器是 CLKGEN0 index `0x64`
（`0x1f201790`），bit0 disable、bit1 invert、bits5:2 source、bit6 glitch-free enable、
bit7 reserved/R-W 但保持。source 表：`0x0` 12MHz、`0x1` 20M、`0x2` 32M、
`0x3` 36M、`0x4` 40M、`0x5` 43.2M、`0x6` 54M、`0x7` 62M、`0x8` 72M、
`0x9` 86M、`0xA` 名字 `g_nfie_clk_emmcpll` 但速率未定、`0xB` PLL 1x、
`0xC` PLL 2x、`0xD` 300kHz、`0xE` 24M、`0xF` 48M。

## CLKGENx 地址参数

| 块 | 物理 base | size | 目前 DTS 状态 |
|---|---|---|---|
| CLKGEN0 | `0x1f201600` | `0x200` | 有节点（上面） |
| CLKGEN1 | `0x1f206600` | `0x200` | 不在 eMMC 路径；无节点 |
| CLKGEN2 | `0x1f201400` | `0x200` | `reg_ckg_fcie_syn`（index 0x0C/`0x1f201430`）是 2-bit source select，四 parent 缺资料；无节点 |

## 为什么还有“未定”项

这些不是 CLKGEN0 DTS 节点本身的属性，而是当前树里不存在的时钟 provider 或无法
测量的硬件问题：

1. `0xA`（`g_nfie_clk_emmcpll`）的速率和是否与 4x 相关；
2. clock_gen 其他 source（20/32/36/40/43.2/54/62/72/86/24/48MHz、300k）的
   parent PLL/clock provider；
3. CLKGEN2 `reg_ckg_fcie_syn` 的 4 个 parent 名称/速率（bits1:0 已确认是 source select）；
4. CLKGEN1 per-clock 表（本机 eMMC 不使用）；
5. PLL 200MHz 行实际接近 192MHz 还是 200MHz，需频率实测。

一旦这些 provider/资料出现，CLKGEN0 的 `clocks` 列表可以增加对应 parent，
CLKGEN2 可以按其 source select 建 mux 节点；在那之前强行写 fixed-clock 或猜 parent
会破坏上游 DTS 的可信度。
