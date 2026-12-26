# 436 · Web 搜索结果（GOP source/ODCLK/IDCLK）

## 找到的资料

- MST786 datasheet（同族 MStar，非 M7642/MT9652）：
  - CLKGEN0 `CKG_GOPG0` 位定义：
    - source 选择 00: `clk_odclk_p`
    - 01: `clk_idclk2_p_gate`
    - 10: `clk_idclk1_p_gate`
    - 11: `XTAL` / `clk_occ_frc_p`
  - `CKG_IDCLK0` 的 source 列表含 `ODCLK`、`XTAL`、`ADC`、`DVI`、`VD`、`DCO` 等；
  - `CKG_ODCLK[3:0]` 另有 source 选择；这些是同族字段语义，不是 M7642 的速率表。
- 搜到的 M7642 资料是 eMMC PLL/GOP 相关补丁和 DTS 补丁（本仓库外发补丁），
  没有 M7642 GOP clock source parent/rate。
- 没找到公开的 M7642/MT9652 datasheet、CKG_ODCLK/CKG_IDCLK 表或
  MStar clock manager 源码。

## 结论

公开网页只能确认 GOP source 的**名字/位组合**，不能确认 M7642 的
ODCLK/IDCLK1/IDCLK2 父时钟和速率。MST786 的 source 数值表与 M7642 不同
（此前 vendor 资料已明确），不能把 MST786 表直接写进 M7642 DTS。

因此 GOP source mux 仍不能安全建模；需要 M7642/MT9652 的 clock tree 或
CKG_ODCLK/CKG_IDCLK 寄存器/频率资料。

## 参考 URL

- MST786 datasheet CLKGEN0:
  http://linux-chenxing.org/cedric/mst786_ds_v01maite_new.pdf#34
- MST786 datasheet CLKGEN0/IDCLK0:
  http://linux-chenxing.org/cedric/mst786_ds_v01maite_new.pdf#35
- MStar M7642 eMMC PLL patch (no GOP rates):
  https://patchew.org/linux/20261210082710.7-1-emfox@debian.org/
