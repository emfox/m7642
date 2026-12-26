# 433 · clock provider 剩余边阻塞：缺 vendor 资料

连续 3 轮检查后的具体结论：

1. **GOP source mux 父时钟/速率不可得**
   - `mstar-4.9/drivers/mstar2/hal/m7322/gflip/mhal_gflip_reg.h` 只有
     ODCLK/IDCLK2/IDCLK1 的 bit 取值；
   - `mstar-4.9/drivers/mstar2/drv/clkm/` 只有 Kconfig，没有 clock manager 源码；
   - `utpa2k.ko`/`mik.ko` 字符串没有 ODCLK/IDCLK 频率/父时钟表；
   - vendor runtime DTB 没有 clocks 属性，Android CCF 的 `clk_summary` 为空。
2. **UART0/IR/RTC 已确认没有 mainline gate 可补**
   - UART0 只有 `REG_TOP_CKG_UART_SRC` source mux，没有 gate；UART1/2 的 gate
     不存在于当前 mainline UART0 节点；
   - RTC 的 `REG_PM_CKG_RTC` 是 source switch，不是 gate；
   - IR 用 XTAL/divider，无 CKG gate；
   - 因此不应给 UART0/IR/RTC 强行增加 `clocks`。
3. **CLKGEN2 FCIE_SYN / CLKGEN1 / GOP power-domain**
   - 没有父时钟、per-clock 表或 power-domain 资料；
   - GOP 的寄存器级 reset（`G_CTRL0_RST`）已在 driver 中，未发现独立 reset/power
     控制器。

已完成且可复现的边：GOP0/GOP1/GOP2 gates、GOP binding/DTS clocks、
`devm_clk_get_enabled()`、COMMON_CLK 依赖、MAINTAINERS clock/driver 路径；
disp7 实机验证显示正常。

仍需 M7642 CKG/GOP source 时钟树、CLKGEN2/CLKGEN1 文档或 power-domain 资料。
